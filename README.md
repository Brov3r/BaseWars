<div align="center">
    <h1>BaseWars</h1>
</div>

<p align="center">
    <img alt="Garry's Mod" src="https://img.shields.io/badge/Garry%27s%20Mod-gamemode-blue">
    <a href="https://github.com/Brov3r/BaseWars/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Brov3r/BaseWars?color=green"></a>
    <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=3868207960"><img alt="Steam Workshop" src="https://img.shields.io/badge/Steam-Workshop-1b2838?logo=steam"></a>
    <a href="./LICENSE"><img alt="License" src="https://img.shields.io/github/license/Brov3r/BaseWars"></a>
    <br>
    <a href="https://github.com/Brov3r/BaseWars/actions/workflows/code-quality.yml"><img alt="Code Quality" src="https://github.com/Brov3r/BaseWars/actions/workflows/code-quality.yml/badge.svg?branch=main"></a>
    <a href="https://github.com/Brov3r/BaseWars/actions/workflows/localization.yml"><img alt="Localization" src="https://github.com/Brov3r/BaseWars/actions/workflows/localization.yml/badge.svg?branch=main"></a>
</p>

**BaseWars** is a Garry's Mod gamemode: build a base, defend it and raid your opponents.

## 📸 Demo

<p align="center">
    <a href="./assets/turret-defense.jpg"><img src="./assets/turret-defense.jpg" width="32%" alt="Automated turrets tracking an enemy"></a>
    <a href="./assets/money-printer.jpg"><img src="./assets/money-printer.jpg" width="32%" alt="Money printer showing paper, heat and power usage"></a>
    <a href="./assets/gas-zone.jpg"><img src="./assets/gas-zone.jpg" width="32%" alt="Player entering a gas-filled tunnel"></a>
    <br>
    <a href="./assets/skill-tree.jpg"><img src="./assets/skill-tree.jpg" width="32%" alt="Bulwark skill tree and Vitality upgrade"></a>
    <a href="./assets/cosmetics-shop.jpg"><img src="./assets/cosmetics-shop.jpg" width="32%" alt="Cosmetics shop with an outfit preview"></a>
    <a href="./assets/achievements.jpg"><img src="./assets/achievements.jpg" width="32%" alt="Achievement progress and rewards"></a>
</p>

[View all screenshots](./assets/)

## 🏗️ Features

- Build a secure base with fading doors, keypads, traps and automated turrets.
- Connect printers to generators, automate paper delivery and keep machines cool to prevent fires.
- Raid solo or with a faction. Scan opponents with radar, disable defenses with EMPs and breach walls with C4.
- Earn XP, advance through the skill tree and use temporary boosters.
- Unlock achievements, complete daily tasks and claim rewards from referrals and promo codes.
- Spend coins in the built-in cosmetics shop on accessories, trails and Steam Workshop player models.
- Build your reputation and collect bounties on wanted players.
- Manage players and monitor performance with the built-in admin panel and anti-lag tools.

## 🚀 Quick Start

1. Copy `BaseWars` to `garrysmod/gamemodes/`.
2. Restart the server.
3. Select a `bw_*` map.

## ⚙️ Configuration

Shared settings live in `gamemode/sh_config.lua`.

## 🔌 Addon API

| Area | Realm | Common calls |
| --- | --- | --- |
| [Balances](./gamemode/modules/cl_playerdata.lua) | Shared | `ply:GetMoney()`, `ply:HasMoney(amount)`, `ply:GetCoins()` |
| [Payments](./gamemode/modules/sv_database.lua) | Server | `ply:AddMoney(amount, reason)`, `ply:RemoveMoney(amount, reason)` |
| [Transfers](./gamemode/modules/sv_database.lua) | Server | `ply:TransferMoney(target, amount, reason)`, `ply:TransferCoins(target, amount, reason)` |
| [Progression](./gamemode/sh_config.lua) | Shared | `ply:GetLevel()`, `ply:GetExp()`, `ply:GetKarma()` |
| [Rewards](./gamemode/modules/sv_database.lua) | Server | `ply:AddExp(amount, reason)`, `ply:AddCoins(amount, reason)` |
| [Factions](./gamemode/modules/sh_factions.lua) | Shared | `ply:GetFaction()`, `ply:GetFactionRank()`, `ply:IsFactionMember(other)` |
| [Raid status](./gamemode/modules/sv_raidapi.lua) | Server | `BW.Raids.InRaid(ply)`, `BW.Raids.GetRaid(ply)`, `BW.Raids.GetCooldown(ply)` |
| [Raid rules](./gamemode/modules/sv_raidapi.lua) | Server | `BW.Raids.AreOpponents(ply, other)`, `BW.Raids.CanDamage(ply, ent)` |
| [Raid actions](./gamemode/modules/sv_raidapi.lua) | Server | `BW.Raids.Scan(ply, target)`, `BW.Raids.StartRaid(ply, target)` |
| [Ownership](./gamemode/modules/sh_cppi.lua) | Shared | `ent:CPPIGetOwner()` when CPPI is enabled |
| [Permissions](./gamemode/shared.lua) | Shared | `BW.RoleID(ply)`, `BW.HasAccess(ply, permission, fallback)` |
| [Notifications](./gamemode/modules/sh_notify.lua) | Shared | `ply:Notify(BW.NotifyType.Success, text, seconds)` |
| [Localization](./gamemode/sh_localization.lua) | Shared | `BW.TextFor(ply)`, `BW.Translate(key, ply)` |

Profile getters can return `nil` while loading. Clients can read money, coins and XP only for `LocalPlayer()`.
Large balances use decimal strings. Use `HasMoney` to check affordability.

Payments, transfers and raid actions return `ok, err`. Scan the target before starting a raid.
Server hooks include `BW.ProfileChanged`, `BW.PlayerScanned`, `BW.RaidStarted` and `BW.RaidEnded`.

## ⚖️ License

This project is licensed under the [MIT License](./LICENSE).
