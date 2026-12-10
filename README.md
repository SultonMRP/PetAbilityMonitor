# Pet Ability Monitor

Hunter helper for **WoW Forever / Camelot** (`## Interface: 16001`). Growl and stance at a glance, a ping when the pet learns a new ability, a hunger popup with a Feed click, Beast Training search, Tracker Selector on your bar, and optional Assist / threat prompts.

**Version 1.0.4.** `/pam` opens options (Esc → AddOns → Pet Ability Monitor). Icons are visual only (click-through). They do not click the pet bar for you.

## Use

- **Pet status icons** — Growl and stance next to your pet. Drag when unlocked (`/pam unlock`).
- **Learn** — sound (and optional popup) when the pet learns an ability. Ping matches every pet-bar rank, not only rank 1.
- **Auto Feed** — hunger popup, click a food or **Feed**. `/pam feed` for a snack. If Auto Feed Pet is also loaded, disable that addon so you do not get two popups.
- **Beast Training** — search on the stock trainer window (the Beast Training spell). Type a name and press Enter. Misses go gray. Train is left alone.
- **Tracker Selector** — put it on a bar. Left-click uses the selected Track. Right-click opens the list. Shift-right-click keeps it open; right-click the bar icon again to close it.
- **Aggro Check** (off until you turn it on) — Assist pets get a Defensive prompt.
- **Threat watch** (off until you turn it on) — combat percent left of Growl, or **Aggro** if you have the mob.

## Options

Esc → Options → AddOns → Pet Ability Monitor, minimap button, or `/pam`.

`/pam show`  `/pam hide`  `/pam lock`  `/pam unlock`  `/pam sound`  `/pam stance`  `/pam feed`

**Defaults** sits to the left of Close and resets this addon to shipped settings. Leave combat first.

Settings are saved per character.

## Install

Unzip `PetAbilityMonitor` into `Interface\AddOns`. Enable it. A new or changed TOC needs a full client quit and login, not `/reload`.

Forever / Camelot only (`## Interface: 16001`). Not for Retail or Classic Era.

Repository: https://github.com/SultonMRP/PetAbilityMonitor
