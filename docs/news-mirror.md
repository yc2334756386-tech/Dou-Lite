# DouGlass 公告与更新

DouGlass 从 [yuyunapi.online](https://yuyunapi.online) 获取公告、版本信息和更新日志。GitHub 提供备用来源。

- 发布公告时，编辑 GitHub 默认分支的 [docs/announcement.md](announcement.md)。文件支持 Markdown 和 HTML。清空文件即可撤下公告。
- 发布新版本时，在 GitHub Releases 发布正式版本，上传 IPA 和对应的 SHA256.txt，并把变更写进发布说明。IPA 文件名使用 `DouGlass-版本号-unsigned.ipa`。
- 以上变更会触发 [Cloudflare 发布流程](https://github.com/yc2334756386-tech/DouGlass/actions/workflows/publish-news.yml)。也可以从该页面手动重新同步。

客户端读取 `/announcement.json`、`/releases/latest.json` 和 `/releases/v版本号.json`。网站同时提供当前版本的 IPA 下载入口。
