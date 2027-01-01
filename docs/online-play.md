# Playing online

**English** · [Русский](online-play.ru.md)

The public test APK has no game server configured. For **Play online**, [build the lab client](../HOWTOINSTALL.md) with the public CA certificate of your local `0.3.0` server. Connect every device to that same server using ADB reverse.

The lab client checks GitHub for update status only. When maintenance is active or your build is below the online minimum, you can still play locally and over Bluetooth. Check again in **Profile & stats → Check for updates**. If an upgrade is required, rebuild with the lab CA. GitHub does not receive your profile, messages or game data.

## Create a profile

Open **Play online** and choose **Create profile**. Enter up to 16 characters, including at least one Latin or Russian letter or digit. Spaces inside a name, dots, underscores and hyphens are allowed. You can also start with a guest name and change it later. Your public ID stays the same. Tap the players button at the table to see opponents’ names, IDs and results for this type of game.

The server stores your results. This installation keeps the private profile credential and seat credentials separately in protected Android storage. Your ID alone cannot restore access. Clearing app data or uninstalling the app can leave you without access to the profile. There is no account transfer.

## Friends and messages

Open **Friends** in **Play online**. Enter a public ID or select a human from the player list at the table. Messaging starts after acceptance. You can cancel a pending request, remove a friend or block a player. Unblocking does not restore the friendship.

Status is hidden by default. If enabled, friends can see activity in the online section and an approximate last visit. The server persists relationships, blocks and visibility preferences.

Use one line of up to 240 characters. HTTPS protects the connection. The server can read the text. Up to 50 messages per conversation stay in server memory for at most 24 hours. A server restart, removal or block clears the chat for both participants. Use test profiles.

## Invite a friend

Choose **Create room**, set the number of seats and add bots if desired. Use **Invite by link** once per guest. The link admits the first person who uses it within 15 minutes. Keep it private. The host can revoke outstanding links. A six-digit room code is also available.

Opening a link enters the room with your existing profile or a new guest profile. Finish or cancel an active search first. An invitation cannot take over a seat at an existing table. After a connection loss, open **Play online** again on the same device.

## Choose opponents

**Quick play** matches players by rating in Sochi to 10. After 15 seconds bots can fill vacancies if everyone agrees. In a private room, the host can choose bot levels up front or use **Start with bots** while waiting. If a guest just joined, check the updated roster. Bot names persist for the lifetime of the table.

Human-only quick games affect the competitive rating. Games with bots count toward practice. Private human tables have a separate friendly score. Winning against stronger opponents earns more points. The server averages pair results across opponents so adding seats does not multiply the reward.

See the [integration notes](../ICD.md) for link configuration and the server compatibility checks.
