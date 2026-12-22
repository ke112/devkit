# 飞书发版物料导入

## 每次发版怎么填

每个语种一行。「语言」和「更新描述」是必需表头，其他物料列按需填写。列的顺序可以调整，同一表头只能出现一次。

| 飞书表头 | 本地字段 | 填写说明 |
| --- | --- | --- |
| 语言 | `locale` | 例如英语、印尼语 |
| App名 | `name` | 商店展示名称 |
| 更新描述 | `whatsNew` | 本版本的更新说明 |
| 副标题 | `subtitle` | 商店副标题 |
| 推广文本 | `promotionalText` | 商店推广文案 |
| 描述 | `description` | 完整应用描述。EULA 标题和链接与正文放在同一单元格，保留换行 |
| 关键词 | `keywords` | 按原顺序用英文逗号或换行分隔 |

打开目标子表，复制带 `sheet=…` 参数的链接，粘贴到 DevKit「iOS App 发版」的「飞书表格」，点「导入物料」。换文档或子表只需粘贴新链接。物料写入 `localizations/<locale>/metadata.json`。缺少可选列或单元格为空时保留本地对应字段。表里的「版本号」不影响发版版本。

## 表头改名时改哪里

在「iOS App 发版」右上角点「示例配置」，选择「物料规则」，点「编辑本地规则」。默认会打开通用规则 `feishu-profile.json`，第一次打开时从内置示例复制。所有使用通用规则的文档共享修改。

例如列名从「更新描述」改为「版本亮点」，在 `fields` 里把 `"更新描述": "whatsNew"` 改成 `"版本亮点": "whatsNew"`。按 ⌘S 保存，再点「导入物料」就会读取新列。

## 仅为特殊格式设置专属规则

如果只有一份文档使用不同格式，可以为它单独配置。已有专属规则时，「编辑本地规则」会直接打开该文件。导入时优先使用专属规则，其次使用本地通用规则，最后使用内置规则。所选规则格式有误或缺少必需表头时，导入会停止。

1. 从链接的 `/wiki/`、`/sheets/` 或 `/spreadsheets/` 后取出文档标识。例如 `https://example.feishu.cn/wiki/Abc123?sheet=Xy456` 的文档标识是 `Abc123`。
2. 在 Finder 按 `⌘⇧G` 前往 `~/Library/Application Support/DevKit/AppStoreRelease`，新建 `feishu-profiles` 文件夹。把专属规则保存为 `feishu-profiles/Abc123.json`。使用独立脚本时，通用规则文件和专属规则文件夹都放在 `--config` 指定的配置文件旁。

假设另一份文档这样填：

| Language | Release notes | Store subtitle |
| --- | --- | --- |
| English (US) | Improved search. | Find your next game |

对应的 `Abc123.json` 为：

```json
{
  "layout": "languages_in_rows",
  "range": "A1:H300",
  "language_header": "Language",
  "fields": {
    "Release notes": "whatsNew",
    "Store subtitle": "subtitle"
  },
  "locale_map": {
    "English (US)": "en-US"
  }
}
```

- `layout` 选择语种排列方式。每行一个语种用 `languages_in_rows`。若首行是 `Language | English (US) | …`，下方每行是一个字段，则用 `languages_in_columns`，其余配置相同。
- `range` 指定当前子表中包含完整表头和所有语种的矩形区域，省略时读取 `A1:U200`。
- `language_header` 指定语种表头。`fields` 中的表头必须出现，`optional_fields` 中的表头存在时才导入。两组映射不可重复使用表头或目标字段。可用目标字段为 `whatsNew`、`name`、`subtitle`、`promotionalText`、`description`、`keywords`、`supportUrl`、`marketingUrl`、`privacyPolicyUrl`。关键词支持英文逗号或换行分隔。
- `locale_map` 写明表内的语言名称及其 App Store locale。DevKit 的「语种映射（可选）」留空即使用文档规则；已有发版配置填了语种映射时，按发版配置中的语言名称和范围导入。「跳过语种」仍然生效。

首次接入的 Mac 需要已安装 `lark-cli`，且使用的飞书身份能读取目标文档。导入只写本地物料。线上发布继续使用独立的「确认上传」操作。
