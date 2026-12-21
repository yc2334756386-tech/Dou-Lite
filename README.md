<p align="center"><img src="docs/brand/icon.png" width="88" alt="Dou Lite 图标"></p>

<h1 align="center">Dou Lite</h1>

<p align="center">项目原名 DouGlass，现已更名为 Dou Lite。</p>

<p align="center">在 iPhone 和 iPad 上刷视频，主打极简流畅的第三方抖音客户端。</p>

<p align="center"><a href="https://github.com/yc2334756386-tech/Dou-Lite/releases/download/v0.24.2/DouGlass-0.24.2-unsigned.ipa"><strong>下载 0.24.2 未签名 IPA</strong></a> · <a href="https://yuyunapi.online/downloads/v0.24.2/DouGlass-0.24.2-unsigned.ipa">镜像下载</a> · <a href="https://github.com/yc2334756386-tech/Dou-Lite/releases/tag/v0.24.2">发行说明与校验文件</a> · <a href="CHANGELOG.md">完整更新日志</a> · <a href="PRIVACY.md">隐私说明</a></p>

Dou Lite 是基于 [DouDuo](https://github.com/81199000/DouDuo) 独立维护的 iOS 和 iPadOS 客户端，保留推荐、关注、搜索、点赞和收藏。安装需要 iOS 或 iPadOS 18 及以上，系统液态玻璃需要 26 及以上。

**GitHub 下载太慢？** 试试[点击这里下载](https://yuyunapi.online/downloads/v0.24.2/DouGlass-0.24.2-unsigned.ipa)。

## 0.24.2 更新日志

- 新增圣诞节主题样式，2026 年 12 月 26 日零点（北京时间）自动关闭。
- 评论和私信的照片选择器打开后定位到底部，方便选择最新照片。
- 优化性能，提升稳定性。
- 评论发送 MJ，去试试吧！

## 0.23.9 更新日志

- 优化作品缓存逻辑，提前准备后续作品，减少连续浏览时的等待。
- 新增发表评论、回复、评论点赞和发送弹幕等互动功能。
- 评论和回复正文支持自定义字体、字号和颜色。
- 提高搜索结果页首屏的用户匹配准确度。
- 「更多设置」新增右侧侧滑返回。
- **私信**修复退出后再次打开同一会话偶尔失败的问题。

### 播放与画质

- **修复变速卡顿。** 作品播放由 iOS 原生播放器切换到 **SGPlayer**，解决长按加速、调整倍速和松手恢复时的音画顿挫。
- **上滑无级变速。** 长按后上滑，倍速随手指移动线性变化，松手恢复原速。
- **改善画质与音质。** 实际试用中，可感受到换用 SGPlayer 后画面细节和声音表现的改善。
- 更多设置已移除画中画。

### 推荐与交互

- 优化首页推荐排序，推荐结果更接近官方客户端的体验。
- 优化页面过渡和作品切换动画，提升整体流畅度与稳定性。
- 公告与版本状态自动同步。「更多设置」的关于区可查看当前版本的更新日志。

- **修复推荐页持续加载和补货逻辑。** 提前请求下一批作品，遇到空批次或网络波动时自动重试，减少刷到底后的等待。

## 界面预览

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/preview/profile-0.21.68.png" width="360" alt="Telegram 风格的大头像个人主页"><br>个人主页</td>
    <td align="center" width="50%"><img src="docs/preview/playback-0.21.68.png" width="360" alt="作品播放页与液态玻璃操作栏"><br>作品播放</td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/preview/search-results-0.21.68.png" width="360" alt="搜索页的相关搜索、用户卡片与双列作品"><br>搜索结果</td>
    <td align="center" width="50%"><img src="docs/preview/discovery-0.21.68.png" width="360" alt="搜索页「猜您想看」的双列推荐作品"><br>猜您想看</td>
  </tr>
</table>

## 播放与清屏

拖动进度条时可预览目标画面，松手后跳转。目标画面准备较慢时会显示缓冲提示。在「更多设置」可切换智能、高清和原画，原画由平台提供。

双指缩放可进入清屏，清屏时可以用单指拖动画面，点恢复即可退出。还可按需开启后台音频和自动上滑，并调整弹幕的范围、大小、颜色和字体。

## 视频和评论留在同一屏

打开评论时，视频或图文缩到上方，保持原来的播放或暂停状态。点「展开回复」可在原评论下阅读后续对话，收起再打开会回到上次的阅读位置。

可以查看回复对象，点可识别的 @ 名字进入用户主页。评论里的图片和 GIF 可预览或保存。点表情可回复，长按可保存。评论区背景可选纯色或毛玻璃。

## 搜索、收藏与图文实况

- **搜索。** 支持双列历史、联想词、用户作品预览，以及按最新或最多点赞排列作品。「猜您想看」会提前准备未看的推荐作品。
- **个人列表。** 作品、喜欢和收藏优先显示平台封面，可按关键词查找。别人的主页可按最新或最热排列作品，也可定位刚刚看过的那一条。
- **图集与原声。** 可拖动图轨预览缩略图，按标记重播实况，或把静态图和实况一并保存到相册。原声页可查看使用同一原声的作品，收藏音乐可按列表循环播放。

## 外观与消息

「外观调节」可分别设置浅色和深色亮度，也能调整玻璃色调及选中背景亮度。界面默认最高请求 80 Hz，支持高刷的设备可在更多设置中开启强制 120 Hz。

信息页优先显示本机缓存，再同步私信、互动和新关注。同步默认间隔 10 分钟，间隔和未读红点都能在更多设置中调整。私信同步取决于账号、网络和平台页面状态。

## 下载与安装

1. 下载 `DouGlass-0.24.2-unsigned.ipa`，可用同页的 `SHA256.txt` 校验文件。 [0.24.2 发行页](https://github.com/yc2334756386-tech/Dou-Lite/releases/tag/v0.24.2)
2. 使用适合自己设备的签名方式安装。IPA 为 arm64 未签名包。
3. 需要账号的功能请在应用内打开的抖音官方页面完成登录和验证。

## 源码与许可

项目使用 C++20 实现播放策略、搜索索引和交互逻辑，并通过 Objective-C++ 接入 iOS 系统框架。 [0.24.2 源码](https://github.com/yc2334756386-tech/Dou-Lite/tree/source-0.24.2)

Dou Lite 基于 DouDuo 的 MIT 版本独立维护，与抖音无隶属关系。 [上游项目](https://github.com/81199000/DouDuo) · [LICENSE](LICENSE) · [NOTICE](NOTICE.md)
