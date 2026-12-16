<p align="center"><img src="docs/brand/icon.png" width="80" alt="抖音极简版图标"></p>

<h1 align="center">抖音极简版 · DouGlass</h1>

<p align="center">在 iPhone 和 iPad 上刷视频、同屏读评论，也能搜回以前收藏的作品。</p>

<p align="center"><a href="https://github.com/yc2334756386-tech/DouGlass/releases/download/v0.21.68/DouGlass-0.21.68-unsigned.ipa"><strong>下载 0.21.68 未签名 IPA</strong></a> · <a href="https://github.com/yc2334756386-tech/DouGlass/releases/tag/v0.21.68">发行说明与校验文件</a> · <a href="CHANGELOG.md">更新日志</a> · <a href="PRIVACY.md">隐私说明</a></p>

DouGlass 是基于 [DouDuo](https://github.com/81199000/DouDuo) 独立维护的 iOS 和 iPadOS 客户端，保留推荐、关注、搜索、点赞和收藏。安装需要 iOS 或 iPadOS 18 及以上，系统液态玻璃需要 26 及以上。

## 0.21.68 更新

- **Telegram 风格个人主页。** 采用大头像布局，上滑时头像逐渐缩小，继续滑动收进灵动岛，向下滑动可展开。
- **长按加速。** 优化长按加速、上滑换档和松手恢复时的播放衔接。目前看，卡顿有所缓解，欢迎反馈实际表现。
- **评论子回复。** 加强缩进和回复关系的展示，让对话层级与回复对象更容易看清。
- **更多动画效果。** 为主页、头像、搜索等交互加入更多过渡动画。
- **私聊消息修复。** 参考 DouDuo 的私信接入，修复私聊中查找不到消息的问题。 [DouDuo 项目](https://github.com/81199000/DouDuo)
- **搜索页「猜您想看」。** 在搜索页浏览推荐作品，支持双列展示和继续加载。
- **双指缩放作品。** 双指缩放进入清屏，单指拖动画面，查看作品细节。

更多功能请前往项目下载页体验。 [下载 0.21.68](https://github.com/yc2334756386-tech/DouGlass/releases/tag/v0.21.68)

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

双指缩放可进入清屏，清屏时可以用单指拖动画面，点恢复即可退出。还可按需开启后台音频、画中画和自动上滑，并调整弹幕的范围、大小、颜色和字体。

## 视频和评论留在同一屏

打开评论时，视频或图文缩到上方，保持原来的播放或暂停状态。点「展开回复」可在原评论下阅读后续对话，收起再打开会回到上次的阅读位置。

可以查看回复对象，点可识别的 @ 名字进入用户主页。评论里的图片、表情包和 GIF 可在应用内预览或保存。评论区背景可选纯色或毛玻璃。

## 搜索、收藏与图文实况

- **搜索。** 支持双列历史、联想词、用户作品预览，以及按最新或最多点赞排列作品。「猜您想看」会提前准备未看的推荐作品。
- **个人列表。** 作品、喜欢和收藏优先显示平台封面，可按关键词查找。别人的主页可按最新或最热排列作品，也可定位刚刚看过的那一条。
- **图集与原声。** 可拖动图轨预览缩略图，按标记重播实况，或把静态图和实况一并保存到相册。原声页可查看使用同一原声的作品，收藏音乐可按列表循环播放。

## 外观与消息

「外观调节」可分别设置浅色和深色亮度，也能调整玻璃色调及选中背景亮度。界面默认最高请求 80 Hz，支持高刷的设备可在更多设置中开启强制 120 Hz。

信息页优先显示本机缓存，再同步私信、互动和新关注。同步默认间隔 10 分钟，间隔和未读红点都能在更多设置中调整。私信同步取决于账号、网络和平台页面状态。

## 下载与安装

1. 下载 `DouGlass-0.21.68-unsigned.ipa`，可用同页的 `SHA256.txt` 校验文件。 [0.21.68 发行页](https://github.com/yc2334756386-tech/DouGlass/releases/tag/v0.21.68)
2. 使用适合自己设备的签名方式安装。IPA 为 arm64 未签名包。
3. 需要账号的功能请在应用内打开的抖音官方页面完成登录和验证。

## 源码与许可

项目使用 C++20 实现播放策略、搜索索引和交互逻辑，并通过 Objective-C++ 接入 iOS 系统框架。 [0.21.68 源码](https://github.com/yc2334756386-tech/DouGlass/tree/v0.21.68)

DouGlass 基于 DouDuo 的 MIT 版本独立维护，与抖音无隶属关系。 [上游项目](https://github.com/81199000/DouDuo) · [LICENSE](LICENSE) · [NOTICE](NOTICE.md)
