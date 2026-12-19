# Mail Outbox (3.3.5)

A World of Warcraft addon for **3.3.5a (Wrath of the Lich King, interface 30300)** that keeps a log of the mail you send: who it went to, the subject, gold, COD and attached items.

Based on Mail Outbox 1.0.2 by DieenDieen (originally written for Cataclysm 4.2), updated for 3.3.5 with bug fixes and new features.

## Install

1. Download this repository (Code → Download ZIP) and extract it.
2. Copy the `MailOutbox` folder inside it into `Interface\AddOns\`, so you have `Interface\AddOns\MailOutbox\MailOutbox.toc`.

## Usage

- Every mail you send is printed to chat and saved to the history.
- Open the history with `/mo`, `/mailoutbox history`, or the **History** tab at the bottom of the mailbox window.
- The newest mail is at the top. Click a column header to sort by it.
- Type in the **Search** box at the top of the history window to find past mail. It matches the date, sender, recipient, subject, body and attached item names. The status line shows how many mails match. Press Escape to clear the search.
- Hover over the **List** or **#items** cell to see every item attached to that mail.

| Command | What it does |
| --- | --- |
| `/mo` | Open the history window |
| `/mailoutbox history` | Open the history window |
| `/mailoutbox config` (or `/mo config`) | Open the options |
| `/mailoutbox clear` (or `/mo clear`) | Delete the stored history |

Options (Interface → AddOns → Mail Outbox): show zero gold/COD, coin icons or plain text, and turn history tracking on or off.

## Changes from 1.0.2

- Only records mail that is actually sent: opening the mailbox, or a send that fails, no longer creates an empty entry. Mail sent by other addons (e.g. Postal) is recorded too.
- Removes the empty entries older versions saved.
- Fixed: an error on a fresh install before options existed; gold or COD that you typed and then cleared still being recorded; items with different enchants or gems being merged; global variables leaking; the history window leaking frames each time it opened.
- New: `/mo`, the History tab on the mailbox, item tooltips, newest-first sorting, and a Clear history option.
- New: a search box in the history window that filters sent mail by date, sender, recipient, subject, body and item names.

## Libraries

Bundled in `MailOutbox/libs/`: LibStub, CallbackHandler-1.0, Ace3 (AceAddon, AceConsole, AceEvent, AceHook, AceGUI, AceConfig, AceLocale, AceSerializer) and lib-st. Each is the work of its own authors and keeps its own license.
