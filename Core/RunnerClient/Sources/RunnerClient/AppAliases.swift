import Foundation

/// Bundle ids for the app names people say most often.
///
/// The phone's `resolve_app` answers offline from a small built-in catalog and otherwise asks
/// the App Store. A name can mean more than one app ("TikTok" in the US store vs Douyin, the
/// same app in the China store), and a wrong answer there opens the wrong app. These ids are
/// tried first, in order; `launch_app` proves each one, so the first id that is installed opens.
/// Every id below is the App Store id of the app, not a guess.
enum AppAliases {
    /// The bundle ids to try for `name`, best first; empty when the name is not a known app.
    static func bundleIDs(for name: String) -> [String] {
        aliases[key(name)] ?? []
    }

    /// The lookup key: lower case, without a trailing "app", spaces collapsed.
    static func key(_ name: String) -> String {
        var text = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix(" app") { text = String(text.dropLast(" app".count)) }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let aliases: [String: [String]] = [
        // Video
        "tiktok": ["com.zhiliaoapp.musically", "com.ss.iphone.ugc.Aweme"],
        "douyin": ["com.ss.iphone.ugc.Aweme", "com.zhiliaoapp.musically"],
        "抖音": ["com.ss.iphone.ugc.Aweme", "com.zhiliaoapp.musically"],
        "youtube": ["com.google.ios.youtube"],
        "netflix": ["com.netflix.Netflix"],
        "twitch": ["tv.twitch"],
        "disney+": ["com.disney.disneyplus"],
        "prime video": ["com.amazon.aiv.AIVApp"],
        "hulu": ["com.hulu.plus"],
        // Music and audio
        "spotify": ["com.spotify.client"],
        "soundcloud": ["com.soundcloud.TouchApp"],
        "music": ["com.apple.Music"],
        "apple music": ["com.apple.Music"],
        "podcasts": ["com.apple.podcasts"],
        // Social
        "instagram": ["com.burbn.instagram"],
        "facebook": ["com.facebook.Facebook"],
        "messenger": ["com.facebook.Messenger"],
        "whatsapp": ["net.whatsapp.WhatsApp"],
        "snapchat": ["com.toyopagroup.picaboo"],
        "telegram": ["ph.telegra.Telegraph"],
        "discord": ["com.hammerandchisel.discord"],
        "x": ["com.atebits.Tweetie2"],
        "twitter": ["com.atebits.Tweetie2"],
        "threads": ["com.burbn.barcelona"],
        "reddit": ["com.reddit.Reddit"],
        "linkedin": ["com.linkedin.LinkedIn"],
        "pinterest": ["pinterest"],
        "tumblr": ["com.tumblr.tumblr"],
        "wechat": ["com.tencent.xin"],
        "微信": ["com.tencent.xin"],
        "weibo": ["com.sina.weibo"],
        // Mail, maps and tools
        "gmail": ["com.google.Gmail"],
        "mail": ["com.apple.mobilemail"],
        "outlook": ["com.microsoft.Office.Outlook"],
        "maps": ["com.apple.Maps"],
        "apple maps": ["com.apple.Maps"],
        "google maps": ["com.google.Maps"],
        "waze": ["com.waze.iphone"],
        "chrome": ["com.google.chrome.ios"],
        "safari": ["com.apple.mobilesafari"],
        "google": ["com.google.GoogleMobile"],
        "notion": ["notion.id"],
        "slack": ["com.tinyspeck.chatlyio"],
        "zoom": ["us.zoom.xos"],
        "teams": ["com.microsoft.teams"],
        "chatgpt": ["com.openai.chat"],
        "claude": ["com.anthropic.claude"],
        // Shopping, travel and money
        "amazon": ["com.amazon.Amazon"],
        "ebay": ["com.ebay.iphone"],
        "shein": ["com.zzkko"],
        "temu": ["com.temu.temu"],
        "aliexpress": ["com.alibaba.iAliexpress"],
        "uber": ["com.ubercab.UberClient"],
        "lyft": ["com.zimride.instant"],
        "airbnb": ["com.airbnb.Airbnb"],
        "booking.com": ["com.booking.Booking"],
        "paypal": ["com.yourcompany.PPClient"],
        "venmo": ["net.kortina.labs.Venmo"],
        "cash app": ["com.squareup.cash"],
        // Apple apps
        "messages": ["com.apple.MobileSMS"],
        "phone": ["com.apple.mobilephone"],
        "camera": ["com.apple.camera"],
        "photos": ["com.apple.mobileslideshow"],
        "settings": ["com.apple.Preferences"],
        "clock": ["com.apple.mobiletimer"],
        "calendar": ["com.apple.mobilecal"],
        "weather": ["com.apple.weather"],
        "notes": ["com.apple.mobilenotes"],
        "reminders": ["com.apple.reminders"],
        "calculator": ["com.apple.calculator"],
        "contacts": ["com.apple.MobileAddressBook"],
        "home": ["com.apple.Home"],
        "health": ["com.apple.Health"],
        "wallet": ["com.apple.Passbook"],
        "files": ["com.apple.DocumentsApp"],
        "app store": ["com.apple.AppStore"],
        "facetime": ["com.apple.facetime"],
        "shortcuts": ["com.apple.shortcuts"],
        "translate": ["com.apple.Translate"],
        "books": ["com.apple.iBooks"],
        "news": ["com.apple.news"],
        "stocks": ["com.apple.stocks"],
        "tips": ["com.apple.tips"],
    ]
}
