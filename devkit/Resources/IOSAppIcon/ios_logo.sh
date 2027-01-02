#!/bin/bash
set -euo pipefail

function usage() {
  cat <<'HELP'
用法：ios_logo.sh [--output-parent <已有目录>] <1024×1024 PNG>

在所选目录下生成 AppIcon.appiconset，默认写入 ~/Desktop。
如果目标已存在，保留旧图标备份。需要 ImageMagick。
  -h, --help   显示帮助
HELP
}

output_parent="$HOME/Desktop"
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    --output-parent)
      if [[ $# -lt 2 || -z "$2" ]]; then
        usage >&2
        exit 1
      fi
      output_parent=$2
      shift 2 ;;
    --) shift; break ;;
    -*) usage >&2; exit 1 ;;
    *) break ;;
  esac
done

if [[ $# -ne 1 ]]; then
  usage >&2
  exit 1
fi

source_icon=$1
if [[ ! -f "$source_icon" ]]; then
  echo "源图标文件不存在"
  exit 1
fi
if [[ "$output_parent" != /* ]]; then output_parent="$PWD/$output_parent"; fi
if [[ ! -d "$output_parent" ]]; then
  echo "输出目录不存在"
  exit 1
fi

if command -v magick >/dev/null 2>&1; then
  identify=(magick identify)
  convert=(magick)
elif command -v identify >/dev/null 2>&1 && command -v convert >/dev/null 2>&1; then
  identify=(identify)
  convert=(convert)
else
  echo "缺少 ImageMagick"
  exit 1
fi

destination="$output_parent/AppIcon.appiconset"
staging_dir=$(mktemp -d "$output_parent/.AppIcon.XXXXXX")
backup_dir=
lock_dir=
function cleanup_icons() {
  if [[ -n "$backup_dir" ]]; then
    local saved_icon="$backup_dir/AppIcon.appiconset"
    if [[ ( -e "$saved_icon" || -L "$saved_icon" ) && ! -e "$destination" && ! -L "$destination" ]]; then
      mv "$saved_icon" "$destination" || echo "请从备份手动恢复图标 $saved_icon" >&2
    fi
    if [[ ! -e "$saved_icon" && ! -L "$saved_icon" ]]; then rmdir "$backup_dir"; fi
  fi
  if [[ -n "$lock_dir" ]]; then rmdir "$lock_dir"; fi
  if [[ -n "$staging_dir" ]]; then rm -rf -- "$staging_dir"; fi
}
trap cleanup_icons EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# 完整生成后再替换输出，输入也可以来自旧 AppIcon.appiconset。
if [[ "$source_icon" != /* ]]; then source_icon="$PWD/$source_icon"; fi
cp "$source_icon" "$staging_dir/icon-1024.png"
if [[ $("${identify[@]}" -format '%m %w %h' - < "$staging_dir/icon-1024.png") != 'PNG 1024 1024' ]]; then
  echo "源图标必须是 1024×1024 的 PNG 文件"
  exit 1
fi

function write_icon_entry() {
  printf '    {"filename":"%s","idiom":"universal","platform":"ios","scale":"%sx","size":"%sx%s"}' \
    "$1" "$2" "$3" "$3"
}

sizes=(20 29 38 40 60 64 68 76 83.5)
{
  printf '{\n  "images": [\n'
  for size in "${sizes[@]}"; do
    for scale in 2 3; do
      if [[ "$size" == 83.5 ]]; then
        if [[ "$scale" == 3 ]]; then continue; fi
        pixels=167
      else
        pixels=$((size * scale))
      fi
      name="icon-${size}@${scale}x.png"
      "${convert[@]}" - -resize "${pixels}x${pixels}" "png:-" \
        < "$staging_dir/icon-1024.png" > "$staging_dir/$name"
      write_icon_entry "$name" "$scale" "$size"
      printf ',\n'
    done
  done
  write_icon_entry icon-1024.png 1 1024
  printf '\n  ],\n  "info": {"author":"xcode","version":1}\n}\n'
} > "$staging_dir/Contents.json"

# 同一输出目录内替换，保留备份供用户恢复。
if ! mkdir "$output_parent/.AppIcon.lock" 2>/dev/null; then
  echo "输出目录无法锁定，请检查写入权限和其他图标生成操作"
  exit 1
fi
lock_dir="$output_parent/.AppIcon.lock"
if [[ -e "$destination" || -L "$destination" ]]; then
  backup_dir=$(mktemp -d "$output_parent/AppIcon.backup.XXXXXX")
  mv "$destination" "$backup_dir/AppIcon.appiconset"
fi
mv "$staging_dir" "$destination"
staging_dir=
if [[ -n "$backup_dir" ]]; then
  printf '旧图标备份 %s\n' "$backup_dir/AppIcon.appiconset"
fi
printf '图标已生成 %s\n' "$destination"
