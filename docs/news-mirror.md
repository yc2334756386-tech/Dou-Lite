# 公告和更新镜像

App 默认读取本仓库的 [公告文件](announcement.md) 和 GitHub Releases 的正式发行版。公告可以使用常用 Markdown、HTML、内联 CSS 和 HTTPS 样式表。链接点击后通过系统打开。只保留注释或清空公告即可撤下。

GitHub 访问不稳定时，可把公告和最新版本信息放到用户可访问的 HTTPS 静态站点，再在「更多设置 → 关于 → 公告与更新镜像」填入完整的 JSON 地址。App 优先读该地址，读取失败时会尝试 GitHub，并保留上次成功读取的内容。

## JSON 格式

~~~json
{
  "announcement": "<p>公告正文，可包含 <a href='https://example.com/help'>链接</a>。</p>",
  "release": {
    "version": "0.21.78",
    "notes": "<style>h2 { color: #2173bd; }</style><h2>更新内容</h2><p>这里写新版说明。</p>",
    "download": "https://example.com/download"
  }
}
~~~

示例版本号和域名需要换成实际值。没有公告用空字符串，没有正式版本信息时可将 release 设为 null。要在 GitHub 无法访问时继续下载，download 指向同一个可访问站点上的下载页或 IPA。

如果继续在 GitHub 统一编辑，可由部署流程在公告提交或正式发行后，把公告文件正文、发行标签和发行说明写入同一份 JSON 并更新镜像。下载文件可随镜像发布。客户端会在回到前台时检查，并在前台每五分钟同步。
