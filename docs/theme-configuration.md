# Double Lite 主题修改指南

## 在 App 里调外观

打开「设置 → 外观 → 外观调节」。选深色、浅色或自动，拖动亮度、玻璃色调和选中背景亮度滑杆。点「重置默认」可以恢复。这里的调整只保存在当前设备。

## 在 Cloudflare 切换节日装饰

1. 登录管理 `yuyunapi.online` 的 Cloudflare 账号。
2. 打开 **Workers KV**，进入 **dou-lite-theme** 命名空间。Worker `dou-lite-theme` 通过名为 `THEMES` 的绑定读取它。
3. 进入 **KV Pairs**，编辑键名为 `theme.json` 的条目。保存前复制原值，方便还原。把下方示例或自定义 JSON 粘进 **Value**，保存。这个条目一般不需要设过期。
4. 打开 `https://yuyunapi.online/theme.json` 查看结果。新版 App 优先读返回的 `skin` 对象，旧版可能只看外层。App 在前台每约 30 秒检查一次。Cloudflare 各地节点也有缓存，等一分钟再看，个别节点可能更久。

## 可编辑字段

| 字段 | 可填的值 | 效果 |
| --- | --- | --- |
| `theme` | `default`、`christmas`、`spring`、`custom` | 依次为关闭装饰、圣诞、春节、自定义 |
| `enabled` | `true` 或 `false`，可省略 | `false` 关闭整套配置，下次拉取时生效。只写 `true` 时默认为圣诞 |
| `hat` | `true` 或 `false`，默认 `true` | 控制主页头像角的贴纸 |
| `snow` | `0`、`1`、`2`、`3`，默认 `2` | 依次为无、少、中、多。控制首页、信息页和个人主页的飘落装饰 |
| `density` | 与 `snow` 相同，可省略 | 两项同时填写时，`density` 优先，通常只写一项 |
| `badge` | Emoji 或短文字 | 头像角的图案。春节默认 🧧，自定义默认 ✨ |
| `particle` | Emoji 或短文字 | 飘落的图案。春节默认 🌸，自定义默认 ✨ |
| `badgeURL` | PNG 的 HTTPS 直链 | 头像角的自定义图片 |
| `particleURL` | PNG 的 HTTPS 直链 | 飘落的自定义图片 |
| `startsAt` | 带时区的 ISO 8601 字符串，可省略 | 从这个时刻开始。北京时间用 `+08:00` |
| `endsAt` | 同上，可省略 | 到这个时刻结束。填写起止时间时，结束要晚于开始 |

不填起止时间时，春节和自定义主题一直生效，直到另行关闭。内置 2026 年圣诞主题按北京时间从 12 月 1 日 00:00 到 12 月 26 日 00:00。要重排圣诞档期，请同时填新的 `startsAt` 和 `endsAt`。时间用字符串写入 KV，Worker 会在公开接口输出供 App 使用的 Unix 秒数。

Emoji 或文字每项最多 32 个 UTF-16 单元，短一点在小装饰上更清楚。两个 PNG 可分别设置，每张最大 **5 MB（5,242,880 字节）**，宽高各不超过 **2048 像素**。建议使用透明底和 256–512 像素素材，服务器应直接返回 PNG。一个位置同时填写文字和 URL 时，头像角会并排显示两种图案，飘落会混合显示两种图案。图片还在加载或加载失败时，先显示配置的 Emoji 或主题默认图案。

当前线上 Worker 已支持春节和自定义模式混搭。使用圣诞模式时，线上 Worker 会忽略自定义 `badge` 和 `particle` 两个字段。如希望立刻使用自定义圣诞图案，选 `custom`，手动填 🎄 和 ❄️ 并设好日期即可。支持圣诞自定义 Emoji 的 Worker 修改位于本地，部署后这两个字段也可用于 `christmas`。

## 准备 PNG 直链

有现成的图片托管时，上传 PNG 后用无痕窗口打开直链确认。页面应直接显示图片，无需登录。只有本地文件时，可以在 Cloudflare 的 **R2 Object Storage** 中选专门存放公开主题素材的桶，点 **Upload** 上传 PNG。在这个桶的 **Settings → Custom Domains** 绑定素材域名，将「域名 + 对象完整路径」填到 `badgeURL` 或 `particleURL`。更换图片时使用新文件名，比如 `hat-v2.png`，方便确认各设备已读取新图。

可对照 Cloudflare 的[上传对象说明](https://developers.cloudflare.com/r2/objects/upload-objects/)和[公开桶说明](https://developers.cloudflare.com/r2/buckets/public-buckets/)。

## 可复制示例

**春节配色**使用内置红包和花瓣。

```json
{"theme":"spring","hat":true,"snow":2}
```

**自定义混搭**请把示例域名换成你的 PNG 直链。去掉两个 URL 就只用 Emoji，去掉 Emoji 字段就只在图片加载时使用主题默认图案。

```json
{
  "theme": "custom",
  "hat": true,
  "snow": 2,
  "badge": "🎄",
  "particle": "❄️",
  "badgeURL": "https://example.com/theme/hat.png",
  "particleURL": "https://example.com/theme/snow.png",
  "startsAt": "2026-12-21T00:00:00+08:00",
  "endsAt": "2026-12-26T00:00:00+08:00"
}
```

**仅保留头像装饰**把 `snow` 改为 `0`。**仅保留飘落**把 `hat` 改成 `false`。

**全部关闭**保存以下内容。

```json
{"theme":"default"}
```

## 直接调整代码

- [SeasonalTheme.hpp](../cpp-client/SeasonalTheme.hpp) 里可以改内置圣诞日期和 PNG 字节上限。
- [DGSeasonalTheme.mm](../cpp-client/DGSeasonalTheme.mm) 里可以改默认图案、头像贴纸位置内的排布、雪花大小、数量与速度。信息页和个人主页共用 `layoutVerticalSnow`。
- [DGAppearance.mm](../cpp-client/DGAppearance.mm) 里可以调 App 的深浅色、玻璃和预览布局。修改这些原生代码之后需要重新编译。
