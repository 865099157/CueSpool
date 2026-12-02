# 热门 BGM 追踪与免费查找

在配乐台菜单「配乐 → 热门 BGM 追踪与查找」打开工具，快捷键为 `⌘⇧T`。无平台账号也能添加观察、生成风格提示或查找免费候选。

## 来源清单

国内首批试用小红书和哔哩哔哩。日期以实际观察的时区为准。来源链接仅由用户在浏览器中主动打开。

| 来源 | 首版入口与可靠度 | 字段、时效与权限缺口 |
| --- | --- | --- |
| 哔哩哔哩 | 手动录入、授权 JSON。可用 B 站音乐的热歌榜或独立音频页作为依据。 | 官方音乐页的热歌榜标注每日 11:00 更新。榜单名次、视频播放量、歌单播放量及用曲次数是不同口径。`audio/au…` 独立音频可作为同曲依据，`video/BV…` 与 `b23.tv` 短链只保留为观察证据。 [哔哩哔哩音乐榜](https://www.bilibili.com/audio/home) · [B 站开放平台](https://open.bilibili.com/doc) |
| 小红书 | 手动录入、授权 JSON。支持笔记标准链接和分享短链作为观察来源。 | 官方帮助列有分享短链和 `/discovery/item/…` 笔记地址。笔记编号仅识别笔记。没有确认独立曲目 ID 时保持独立，由用户手动确认。暂无已核实的全站热歌榜口径和刷新频率。 [官方笔记 URL 指南](https://school.xiaohongshu.com/helper/detail/993?jumpFrom=zhaoshang) |
| 微博、快手 | 暂缓专门适配。 | 先在两平台试用指标和同曲规则。 |
| 抖音 | 手动提交链接或有权使用的观察文件。官方自动榜单暂不支持。 | 官方飙升榜文档展示曲名、作者、排名、使用量、片段时长和链接，数据每天 10 点前产出。该接口需要额外权限，本应用不调用。未查得可用于该免费工具的免授权官方限流方案。 [飙升榜文档](https://open.douyin.com/platform/resource/docs/openapi/data-open-service/tops-data/music-list-data/ascending-songs-list/) |
| TikTok | 手动提交公开 Creative Center 榜单或单视频链接。官方页面的地域和榜单口径可靠，录入内容由观察者核对。 | 商业曲库与全平台热歌口径不同。使用量、周期和排行只填写页面明确给出的值。官方 Business Discovery API 提供商业曲库热门曲目，免凭据自动读取及数据再利用没有确认，首版不接入。 [官方说明](https://ads.tiktok.com/resources/help/article/creative-center) · [Business API](https://ads.tiktok.com/gateway/docs/index?doc_id=1740029165513730&language=) |
| YouTube | 手动提交视频或榜单链接。单支视频的观看量不能作为曲目使用量。 | `mostPopular` 返回热门视频及相关元数据，原生音乐榜和 Shorts 用曲数据是不同口径。API 请求按官方配额计费单元执行，保留与派生数据受开发政策约束；首版不接入。 [视频列表与配额成本](https://developers.google.com/youtube/data/reference/rest/v3/videos/list) · [开发者政策](https://developers.google.com/youtube/terms/developer-policies) |
| Instagram Reels | 自动采集暂不支持。可按「其他来源」保存用户提供的链接。 | 专业账号媒体 API 的可读范围和字段不能代替公开用曲榜。未核实通用音乐榜接口、刷新频率或限流。 [媒体 API](https://developers.facebook.com/docs/instagram-platform/reference/instagram-media/v21.0/) |
| Soundcharts | 第三方服务未接入。 | 官方文档列有 TikTok 每周链接排名接口，属于付费套餐。数据的本地留存、衍生与展示边界须按购买时的合同核对。 [官方套餐说明](https://help.soundcharts.com/en/articles/11394887-which-api-endpoints-are-premium) |

## 从观察到配乐

1. 录入时选择平台、填来源 HTTPS 链接与观察时区，并确认有权记录。授权 JSON 需要逐条填 `authorized: true`。确认使用权是录入者的声明，可加说明；它不说明原曲可免费商用。遇到一条未确认的记录时，整批退回并提示行号。
2. 按平台原指标名和值记录，例如「播放量 2.3万」「话题热度 1.8万」「名次 第14名」。分别映射为播放量、话题热度和榜单名次，保留指标的榜单、地区或周期。能可靠解析的数字提供统一数值，各平台或不同口径的数字保持各自独立。
3. 同曲优先用平台曲目 ID 或经识别的独立音频链接。笔记、视频页和短链仍可作为观察证据，应用只在本地规范格式，不展开短链或用曲名相似度合并。缺少可靠标识时显示「同曲待确认」，可以点「手动确认同曲」。同一曲目的不同观察按时间追加，原始数值和时区保留。完全相同的文件重复导入保持幂等。
4. 手动补录风格、BPM、调性、情绪、乐器、结构、参考时长和是否有人声。缺项保留为未知。旧记录的来源方式、原始指标名、时区或授权缺失时按原样保留，补录获授权的观察后可继续使用其风格。
5. 「应用到生成器」将通用特征附到当前提示词。「找免费替代」将风格、情绪和乐器词交给 Wikimedia Commons 的公开 Action API，候选按文字相关性排序，匹配程度仍需试听。追踪只保存文字观察，曲名和来源链接留在本地。生成导出时按所用引擎提示授权。

## 定时导入与记录边界

「导入 JSON」可立即读取有权保存的元数据。软件开启期间，每分钟检查 `~/Library/Application Support/Vlog BGM Workbench/Trends/inbox.json` 的修改时间。文件缺失时等待，格式错误或授权不完整时保留历史并写入日志。曲目展示完整的已存观察。达到 800 条或 1 MiB 时停止追加并保留已有数据。运行日志保留最近 40 条。

JSON 使用对象数组，单次最多 200 条且文件最大 1 MiB。`observedAt` 使用带 `Z` 或偏移的 ISO 8601。`metrics` 可省略；有指标时 `chart` 应注明统计口径。旧版 `rank` 和 `uses` 导入列需填写原始指标名后转换成 `metrics`。下面为虚构格式例子。

```json
[
  {
    "title": "示例片段",
    "artist": "示例艺人",
    "platform": "哔哩哔哩",
    "chart": "示例热歌榜 · 当日",
    "source": "https://www.bilibili.com/audio/au000000000",
    "platformTrackID": "au000000000",
    "observedAt": "2026-12-01T19:30:00+08:00",
    "authorized": true,
    "authorizationNote": "示例：由资料所有者授权记录",
    "metrics": [
      {"name": "热歌榜排名", "value": "第9名", "kind": "榜单名次"},
      {"name": "播放量", "value": "2.3万", "kind": "播放量"}
    ],
    "features": {"genre": "氛围", "bpm": 78, "mood": "平静", "instrument": "钢琴", "vocals": "纯音乐"}
  }
]
```

`kind` 可用「榜单名次」「用曲次数」「播放量」「话题热度」「其他指标」。`platformTrackID` 应为曲目或音频 ID。来源是小红书笔记时，笔记 ID 留在链接里。

## 许可、限流与二期

仅文件页元数据与许可证链接相符的 CC0、CC BY 3.0、CC BY 4.0 可显示「按该许可可商用」。CC BY 还要求有可用署名。未知、字段冲突、另有权利提示、标记为许可待复核的文件和其他许可证均显示「待确认」。发布前在文件页核对第三方权利，并按适用条款标注同步、剪裁或混音等改动。应用在本地保留最后一轮候选及查证日期，曲库返回 429 或繁忙提示时暂缓请求。 [Commons 复用指南](https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia) · [Action API](https://www.mediawiki.org/wiki/API:Imageinfo) · [Wikimedia 限流](https://www.mediawiki.org/wiki/Wikimedia_APIs/Rate_limits) · [CC 署名 4.0](https://creativecommons.org/licenses/by/4.0/) · [CC0](https://creativecommons.org/publicdomain/zero/1.0/)

音频指纹识别为独立二期。Apple ShazamKit 可匹配声学签名，落地前核对开发者能力、服务协议和商用范围。AcoustID 免费 Web 服务只允许非商用，商用另行联系，文档限制约每用户每秒 3 次。影响接入的付费详情及混音短片的命中率待实测。 [ShazamKit](https://developer.apple.com/shazamkit/) · [AcoustID 服务规则](https://acoustid.org/webservice)
