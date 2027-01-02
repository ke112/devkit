"""蒲公英上传与 iOS 图标脚本的离线回归。"""

import json
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import unittest

RESOURCES = Path(__file__).resolve().parents[1] / 'devkit/Resources'
UPLOAD = RESOURCES / 'PgyerUpload/upload.sh'
ICONS = RESOURCES / 'IOSAppIcon/ios_logo.sh'
SYSTEM_PATH = '/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin'


class DeveloperScriptTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.env = {'HOME': str(self.root), 'PATH': f'{self.bin}:{SYSTEM_PATH}'}

    def stub(self, name, content):
        command = self.bin / name
        command.write_text('#!/bin/bash\n' + content + '\n')
        command.chmod(0o700)

    def script(self, script, *args, shell='/bin/bash', stdin=''):
        return subprocess.run(
            [shell, '-x', str(script), *map(str, args)],
            env=self.env, input=stdin, text=True, capture_output=True, timeout=20,
        )

    def mock_upload(self):
        if not shutil.which('jq', path=SYSTEM_PATH):
            self.skipTest('jq unavailable')
        self.env['DATE_COUNT'] = str(self.root / 'date-count')
        self.stub('date', """if [ "${1:-}" = +%s ]; then
n=0; [ ! -f "$DATE_COUNT" ] || n=$(cat "$DATE_COUNT")
n=$((n+1)); echo "$n" > "$DATE_COUNT"
if [ "$n" -ge 4 ]; then echo 220; else echo 100; fi
else echo fixture-time; fi""")
        self.stub('open', 'echo "$1" >> "$HOME/browser"; exit 9')
        self.stub('sleep', 'exit 0')
        self.stub('curl', r"""set -eu
[[ "$*" != *FAKE_* && -z "${PGYER_API_KEY+x}" ]] || exit 90
config=$(cat)
case "$*" in
*getCOSToken*)
  [[ "$config" == *"_api_key=FAKE_API_KEY"* ]] || exit 91
  printf '%s\n200' '{"data":{"endpoint":"https://upload.invalid","key":"FAKE_BUILD_ID","params":{"signature":"FAKE_UPLOAD_SECRET","x-cos-security-token":"FAKE_SESSION_SECRET"}}}' ;;
*buildInfo*)
  [[ "$config" == *"_api_key=FAKE_API_KEY"* && "$config" == *"buildKey=FAKE_"* ]] || exit 92
  printf '{"code":%s,"data":{"buildKey":"FAKE_BUILD_ID","buildName":"FAKE_API_KEY","buildShortcutUrl":"fixture","buildQRCodeURL":"https://www.pgyer.com/app/qrcode/fixture"}}' "${FIXTURE_BUILD_STATUS:-0}" ;;
*)
  [[ "$config" == *"key=FAKE_"* && "$config" == *"signature=FAKE_"* &&
     "$config" == *"x-cos-security-token=FAKE_"* &&
     "$*" == *'file=@"'*'fixture, build.apk"'* ]] || exit 93
  printf 204 ;;
esac""")
        archive = self.root / 'fixture, build.apk'
        archive.write_bytes(b'fixture')
        return archive

    def test_uploaded_success_survives_whole_minute_and_browser_failure(self):
        archive = self.mock_upload()
        self.env['PGYER_API_KEY'] = 'FAKE_API_KEY'
        for shell in ('/bin/bash', '/bin/zsh'):
            with self.subTest(shell=shell):
                result = self.script(UPLOAD, archive, shell=shell)
                self.assertNotIn('FAKE_', result.stdout + result.stderr)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn('上传用时 2分0秒', result.stdout)
                self.assertIn('发布已成功，无法自动打开链接', result.stdout)
                self.assertIn('https://www.pgyer.com/fixture', (self.root / 'browser').read_text())
                (self.root / 'browser').unlink()
                (self.root / 'date-count').unlink()

    def test_desktop_invocation_reads_stdin_and_returns_links_without_opening_them(self):
        archive = self.mock_upload()
        self.env['PGYER_API_KEY'] = 'FAKE_IGNORED'
        result = self.script(UPLOAD, '--key-stdin', '--no-open', '--', archive, stdin='FAKE_API_KEY\n')
        self.assertNotIn('FAKE_', result.stdout + result.stderr)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse((self.root / 'browser').exists())
        self.assertIn('安装链接 https://www.pgyer.com/fixture', result.stdout)
        self.assertIn('二维码链接 https://www.pgyer.com/app/qrcode/fixture', result.stdout)

    def test_unconfirmed_publication_returns_distinct_status_without_opening_browser(self):
        archive = self.mock_upload()
        self.env.update(PGYER_API_KEY='FAKE_API_KEY', FIXTURE_BUILD_STATUS='1')

        result = self.script(UPLOAD, archive)

        self.assertNotIn('FAKE_', result.stdout + result.stderr)
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn('文件已上传，但 60 秒内未能确认发布结果', result.stdout)
        self.assertFalse((self.root / 'browser').exists())

    def make_png(self, path, size=1024):
        image_tool = shutil.which('magick', path=SYSTEM_PATH) or shutil.which('convert', path=SYSTEM_PATH)
        if not image_tool:
            self.skipTest('ImageMagick unavailable')
        with path.open('wb') as file:
            subprocess.run([image_tool, '-size', f'{size}x{size}', 'gradient:', 'png:-'],
                           env=self.env, stdout=file, check=True, timeout=10)

    def test_icon_dimensions_and_backup_when_source_is_inside_existing_catalog(self):
        output = self.root / '输出, 目录'
        target = output / 'AppIcon.appiconset'
        target.mkdir(parents=True)
        source = target / 'source.png'
        self.make_png(source)
        original = source.read_bytes()

        result = self.script(ICONS, '--output-parent', output, source)

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        manifest = json.loads((target / 'Contents.json').read_text())
        self.assertEqual(manifest['info'], {'author': 'xcode', 'version': 1})
        self.assertEqual(len(manifest['images']), 18)
        self.assertEqual({entry['filename'] for entry in manifest['images']},
                         {path.name for path in target.glob('*.png')})
        for entry in manifest['images']:
            width = float(entry['size'].split('x')[0])
            pixels = int(width * int(entry['scale'][0]))
            png = (target / entry['filename']).read_bytes()
            self.assertEqual(png[:8], b'\x89PNG\r\n\x1a\n')
            self.assertEqual(struct.unpack('>II', png[16:24]), (pixels, pixels))
        self.assertEqual((target / 'icon-1024.png').read_bytes(), original)
        (backup,) = output.glob('AppIcon.backup.*/AppIcon.appiconset/source.png')
        self.assertEqual(backup.read_bytes(), original)
        self.assertFalse(list(output.glob('.AppIcon.*')))

    def test_failed_icon_publish_restores_existing_catalog(self):
        source = self.root / 'source.png'
        self.make_png(source)
        target = self.root / 'AppIcon.appiconset'
        target.mkdir()
        (target / 'existing').write_text('previous catalog')
        self.stub('mv', '''
case "$1" in
    */.AppIcon.*) exit 97 ;;
    *) exec /bin/mv "$@" ;;
esac''')

        result = self.script(ICONS, '--output-parent', self.root, source)

        self.assertEqual(result.returncode, 97, result.stdout + result.stderr)
        self.assertEqual((target / 'existing').read_text(), 'previous catalog')
        self.assertFalse(list(self.root.glob('AppIcon.backup.*')))
        self.assertFalse(list(self.root.glob('.AppIcon.*')))


if __name__ == '__main__':
    unittest.main()
