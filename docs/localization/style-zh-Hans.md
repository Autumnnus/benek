# Simplified Chinese (zh-Hans) style guide

Goal: Benek must read like a built-in macOS app localized by Apple's own mainland-China team. Check phrasing with `apple_find.py zh-Hans "<English>"`. Apple terms: glossary.md §1 (mandatory). App terms: the zh-Hans decisions for glossary.md §2 (glossary-zh-Hans.json).

## Address and tone
- Use **你**, never 您 (Apple: “%@”想访问你的照片; 你可以随时在“设置”>…中重新试用).
- Drop the pronoun when the sentence works without it, as Apple does: “Open at login” → 登录时打开, not 你登录时打开.
- Calm, plain, short. No 啦/哦/呢, no exclamation marks (“You’re All Set!” → 一切就绪).

## Punctuation and spacing (exact characters)
- Full-width in Chinese text: ，。：；？（）、 and quotes “ ” (U+201C/U+201D), nested ‘ ’. Never 「」 or straight quotes.
- **No space** between Chinese and Latin words or numbers. Apple: Apple账户, iCloud储存空间, 打开Wi-Fi, 30分钟, %lld分钟, 大约1小时. Keep spaces only inside Latin runs (Claude Code, Low Power…).
- Ellipsis: one character “…” (Apple: 正在加载…, 设置…). Not “……”, not “...”.
- UI names inside sentences go in “ ”: 打开“系统设置”, 在“访达”中显示. Menu paths use > with no spaces, each step quoted: “系统设置”>“隐私与安全”>“自动化”. Benek’s own pages: “设置”>“工具”>“AI工具”.
- Avoid the English em dash. Replace “X — Y” with ，or ；or a colon. Middle dot separators stay with spaces: %@ · %@ (Apple keeps them).
- Percent and units attach directly: %lld%%, %lld秒, %1$lld小时%2$lld分钟.
- Short labels, captions, buttons: no final 。 Full sentences in descriptions: end with 。

## Phrasing by element
- **Buttons / menu items**: verb + object, no 请. 打开设置, 推出, 稍后设置, 在访达中显示, 退出%@. Toggle state verbs: 打开/关闭 (Apple: Turn On → 打开).
- **Toggles / switch labels**: noun phrase or verb phrase, no 是否. Apple: 在菜单栏显示, 登录时打开.
- **Captions / descriptions**: one plain clause. Apple: Mac未使用时关闭背景音.
- **Status words**: 已+verb for completed states (已连接, 已拷贝, 已保存, 已静音); 正在…+“…” for progress (正在更新…, 正在扫描…).
- **Empty states**: 无/没有 + noun. Apple: 无项目, 无临近日程, 无匹配项. Caption under it: a plain sentence.
- **Errors**: 无法/未能 + verb. Apple: 无法安装“%@”, 未能完成该操作. Fix hint follows after ，or 。: 无法连接服务器。请稍后再试。
- **Permission prompts (InfoPlist)**: say what the access is used for, subject first or 用于… Apple style: 此iPhone的解锁密码会用于保护和访问你的数据。 → Benek: 蓝牙用于在设备连接时将其显示在刘海中。
- **Permission reasons in onboarding**: start with 用于… or 以便…, short: 用于在刘海中显示通知和检测专注模式。
- **Instructions**: 若要…，请… (Apple: 若要更改系统声音，请打开…) only where a goal clause is needed; otherwise plain imperatives without 请 (UI is not a letter).
- **Tooltips**: short verb phrase, no period: 隐藏, 打开正在播放的App.
- **Gestures**: 点按 (click), 右键点按, 按住Control键点按, 拖移/拖到, 双指轻扫, 将指针移到…上, 悬停.
- **Notch states**: open/closed notch = 展开的刘海/收起的刘海; the notch 展开/收起 (not 打开/关闭, which read as launch/turn off). Pin the open notch = 固定; pin a list item = 置顶. This includes the setting “Open on hover” = 悬停时展开 and chips like 点按展开.
- **Camera**: the Mac’s camera is **摄像头** everywhere (permission card, Settings › Permissions, Mirror, call buttons), as in macOS’s own privacy pane (允许下面的应用程序访问你的摄像头) and Apple’s Mac hardware names. This overrides 相机 in glossary.md §1, which is the iPhone Camera app/term; keep 相机 only as a search synonym.
- **App / application**: “App” (Apple zh_CN: 其他App的数据), 应用程序 only for the Applications folder.

## Length
- Chinese characters are about twice as wide as Latin letters; aim for half the English character count.
- Closed notch wings: 2–4 characters (电池, 已连接, 已下载). Buttons and chips: 2–4 characters. Tab names: 2–3. Onboarding headlines: one line, ≤14 characters.
- Cut function words first: drop 的, 你的, 进行, 一个 where meaning holds.

## Avoid (machine-translation tells)
- 您 / 您可以… / 你可以… at the start of every sentence; 请 on buttons.
- 进行 + verb (进行连接 → 连接), 被 passives (被保存 → 已保存), 对…进行.
- Chains of 的 (你的Mac的麦克风的状态 → Mac麦克风状态); 当…的时候 (use …时).
- Literal calques: “这是…” openers, 一个 before every noun, 它 for the app (use Benek or omit).
- Marketing / internet words: 畅享, 尽享, 赋能, 无缝, 一键开启, 黑科技, 神器, 超好用, 快来.
- Mixed-script slips: half-width , . : ( ) in Chinese text; spaces around Chinese words.

## Fixed Apple wording used often
系统设置 · 隐私与安全 · 无障碍 · 完全磁盘访问权限 · 录屏 · 自动化 · 文件和文件夹 · 钥匙串 · 定位服务 · 登录项 · 菜单栏 · 程序坞 · 访达 · 专注模式 · 实时活动 · 锁屏 · 剪贴板 · 提醒事项 · 备忘录 · 低电量模式 · 登录时打开 · 允许 / 不允许 / 始终允许 · 以后 · 稍后设置 · 现在开始 · 继续 · 取消 · 完成 · 推出 · 插图 · 撤销 · 拷贝 / 粘贴
