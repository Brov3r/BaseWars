---@class BWSkillNode # One learnable passive with a permanent source and one effect per rank.
---@field ID string # Stable identifier used for labels and storage.
---@field Index integer # One-based position in the packed network snapshot.
---@field Icon string # Silk icon filename without path or extension.
---@field Value number # Absolute contribution per rank used by the description template.
---@field Bonuses table[] # Signed per-rank contributions with their target filters and conditions.
---@field Source string # Single saved slot shared by all ranks of this skill.
---@field Costs integer[] # Incremental skill point price of each rank.
---@field Totals table<integer, integer> # Accumulated price by rank, including zero.
---@field Parents BWSkillNode[] # Nodes that must all meet the required rank.
---@field Required integer # Minimum rank of each parent, zero at the root.
---@field Effects string[] # Permanent effect identifier by rank.
---@field Ranks table<string, integer> # Rank lookup restricted to this node's own effects.
---@field Row integer # Visual tier, starting at one for the root.
---@field Column integer # Left path at -1, center at zero and right path at 1.
---@field Mechanic? boolean # Event-driven bonus whose values are not flat stat modifiers.
---@field Technique? boolean # True for the selectable three-rank branch skill.
---@field Values? number[] # Per-rank tuning for event-driven passives.
---@field Branch integer # Owning branch in display order.

---@class BWSkillTree : BWModule # Shared catalog, prerequisite graph and point calculations.
---@field Branches table[] # Branches in F4 display order with their local node lists.
---@field Nodes BWSkillNode[] # Network order for the current version of the tree.
---@field ByID table<string, BWSkillNode> # Skill lookup for server triggers.
---@field Catalog table<string, BWEffectModifier[]> # Generated cumulative rank effects on the server.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Skill Tree"
MODULE.Author = "Brov3r"
MODULE.Prefix = "skill."

local players, selfOnly = { Player = true }, { Self = true }
local props, objects = { Prop = true }, { Entity = true }

local function damageType(first, second)
    return function(_, _, info)
        return info:IsDamageType(first) or (second ~= nil and info:IsDamageType(second))
    end
end

local bullet, blast = damageType(DMG_BULLET, DMG_BUCKSHOT), damageType(DMG_BLAST)
local melee, shock = damageType(DMG_CLUB, DMG_SLASH), damageType(DMG_SHOCK)

local function distance(ply, other) return ply:GetPos():DistToSqr(other:GetPos()) end
local function adjacent(ply, other) return distance(ply, other) <= 150 ^ 2 end
local function close(ply, other) return distance(ply, other) <= 300 ^ 2 end
local function far(ply, other) return distance(ply, other) >= 900 ^ 2 end
local function equipment(_, other) return other.IsBWBase == true end

local function farBullet(ply, other, info) return bullet(ply, other, info) and far(ply, other) end
local function plated(ply, other, info) return bullet(ply, other, info) and other:Armor() >= 35 end

local function fastBullet(ply, other, info)
    return bullet(ply, other, info) and ply:OnGround() and ply:GetVelocity():Length2DSqr() >= 180 ^ 2
end
local function steady(ply, other, info)
    return bullet(ply, other, info) and ply:OnGround() and ply:GetVelocity():Length2DSqr() < 20 ^ 2
end

local function add(stat, amount)
    return { Stat = stat, Amount = amount }
end

local function scale(stat, percent, condition, targets)
    return { Stat = stat, Amount = percent, Percent = true, When = condition, Targets = targets }
end

local function dealt(percent, condition, targets)
    return scale("DamageDealt", percent, condition, targets or players)
end

local function taken(percent, condition, targets)
    return scale("DamageTaken", percent, condition, targets)
end

local function skill(id, icon, ...)
    return { ID = id, Icon = icon, Bonuses = { ... } }
end

local function branch(id, icon, color, ...)
    return { ID = id, Icon = icon, Color = color, Nodes = { ... } }
end

-- Event-driven skills use the same persistent rank slots as numeric modifiers.
local function mechanic(id, icon, values)
    local node = skill(id, icon, add("SkillRank." .. id, 1))
    node.Mechanic, node.Technique, node.Values = true, not values, values
    return node
end

-- Keep IDs stable across balance edits. Order within a branch is root, three pairs, then the capstone.
MODULE.Branches = {
    branch("bulwark", "shield", "Sky",
        skill("vitality", "heart", add("SpawnHealth", 4)),
        skill("plating", "shield_add", add("SpawnArmor", 5)),
        skill("reinforced", "bomb", taken(-4, blast)),
        mechanic("heavyweight", "bullet_blue", { 20, 40, 60 }),
        mechanic("tolerance", "arrow_down", { 7, 14, 20 }),
        skill("steel_core", "brick", add("MaxArmor", 15), add("ArmorReserve", 3)),
        mechanic("last_reserve", "heart_delete", { 15, 30 }),
        mechanic("fortress", "medal_gold_1", nil)),
    branch("assault", "gun", "Orange",
        skill("advance", "arrow_right", scale("RunSpeed", 1)),
        skill("point_blank", "arrow_in", dealt(2, close)),
        mechanic("charge", "lightning_go", { 5, 10, 15, 20 }),
        mechanic("last_mag", "gun", { 4, 8, 12 }),
        skill("evasion", "arrow_switch", taken(-2, fastBullet)),
        mechanic("combat_rush", "flag_red", { 8, 15 }),
        skill("adrenaline", "heart_add", add("KillHealth", 4)),
        mechanic("overdrive", "lightning", nil)),
    branch("scout", "lightning", "Cyan",
        skill("quick_step", "arrow_up", scale("WalkSpeed", 3)),
        skill("sprinter", "lightning_go", scale("RunSpeed", 2)),
        skill("spring", "bullet_arrow_up_high", scale("JumpPower", 3)),
        mechanic("parkour", "arrow_down", { 4, 8, 12 }),
        mechanic("roll", "weather_clouds", { 25, 50, 75 }),
        mechanic("escape", "user_go", { 12, 25 }),
        mechanic("stride", "arrow_branch", { 6, 12 }),
        mechanic("double_jump", "star", nil)),
    branch("raider", "bomb", "Amber",
        skill("demolition", "bricks", dealt(4, nil, props)),
        skill("sabotage", "cog_error", dealt(5, equipment, objects)),
        skill("shrapnel", "bomb", dealt(5, blast, props)),
        mechanic("demolition_expert", "lightning", { 10, 20, 30 }),
        mechanic("emp", "wrench", { 2, 3, 5 }),
        mechanic("breach_signal", "brick_error", { 3, 5 }),
        skill("blast_suit", "shield", taken(-15, blast, selfOnly)),
        mechanic("weakness", "house", nil)),
    branch("ranger", "zoom", "Violet",
        skill("long_shot", "zoom", dealt(2, farBullet)),
        skill("steady_aim", "eye", dealt(2, steady)),
        skill("cover", "shield", taken(-2, far, players)),
        mechanic("first_blood", "flag_green", { 5, 10, 15 }),
        mechanic("head_refill", "map", { 3, 1.5, 0.75 }),
        skill("piercer", "shield_delete", dealt(4, plated)),
        mechanic("relocation", "zoom_in", { 4, 6 }),
        mechanic("mark", "award_star_gold_1", nil)),
    branch("survival", "heart_add", "Green",
        skill("recovery", "heart_add", add("HealthRegen", 1)),
        skill("first_aid", "clock_go", add("RecoveryHaste", 1)),
        mechanic("second_chance", "fire", { 40, 60, 80, 100 }),
        skill("field_repair", "wrench", add("ArmorRegen", 2)),
        mechanic("adaptation", "weather_rain", { 5, 10, 15 }),
        skill("reserve", "shield_add", add("ArmorReserve", 10)),
        mechanic("field_medicine", "brick", { 15, 30 }),
        mechanic("emergency", "pill", nil)),
    branch("brawler", "wrench", "Red",
        skill("heavy_hand", "wrench", dealt(4, melee)),
        skill("guard", "shield", taken(-4, melee)),
        mechanic("counter", "heart", { 5, 10, 15, 20 }),
        skill("thick_skin", "user_red", taken(-3, adjacent, players)),
        mechanic("lunge", "shield_delete", { 100, 160, 220 }),
        mechanic("executioner", "shield_add", { 10, 20 }),
        skill("vampire", "heart_add", add("MeleeKillHealth", 8)),
        mechanic("combo", "fire", nil)),
    branch("engineer", "wrench", "Lime",
        mechanic("service", "wrench", { 10, 20, 30, 40, 50 }),
        skill("insulated", "lightning", taken(-5, shock)),
        mechanic("economy", "coins", { 5, 10, 15, 20 }),
        mechanic("battery", "battery", { 4, 7, 10 }),
        mechanic("reinforce", "bricks", { 8, 14, 20 }),
        mechanic("failsafe", "bomb", { 25, 50 }),
        mechanic("grounding", "shield", { 10, 20 }),
        mechanic("repair", "wrench_orange", nil))
}

local costs = { { 1, 2, 4, 7, 10 }, { 2, 4, 7, 11 }, { 4, 8, 14 }, { 10, 17 }, { 4, 5, 13 } }
local rows = { 1, 2, 2, 3, 3, 4, 4, 5 }
local columns = { 0, -1, 1, -1, 1, -1, 1, 0 }
local parents = { {}, { 1 }, { 1 }, { 2 }, { 3 }, { 4 }, { 5 }, { 6, 7 } }
local required = { 0, 1, 2, 2, 1 }

-- Replacing one cumulative effect avoids multiplying earlier ranks of the same skill together.
local function modifiers(bonuses, rank)
    local result = {}
    for i, bonus in ipairs(bonuses) do
        local rule = { Stat = bonus.Stat, When = bonus.When, Targets = bonus.Targets, Skill = true }
        local amount = bonus.Amount * rank
        if bonus.Percent then rule.Multiply = 1 + amount / 100 else rule.Add = amount end
        result[i] = rule
    end
    return result
end

if CLIENT then
    -- Preserve the server's target and predicate boundaries without evaluating a hypothetical hit.
    local targets = { [players] = "Players", [selfOnly] = "Self", [props] = "Props", [objects] = "Equipment" }
    local conditions = {
        [blast] = "Blast", [melee] = "Melee", [shock] = "Shock", [adjacent] = "Adjacent",
        [close] = "Close", [far] = "Far", [equipment] = "Equipment",
        [farBullet] = "FarBullet", [plated] = "Plated",
        [fastBullet] = "FastBullet", [steady] = "Steady"
    }

    -- A conditional heal can inherit a more general skill's contribution.
    local function includeSources(row, related)
        if not related then return 0 end
        for _, source in ipairs(related[1].Sources) do
            row.Sources[#row.Sources + 1] = source
        end
        return related[1].Total
    end

    local function compareMovement(groups, movement)
        local function speed(stat, minimum)
            local base, rows = movement[stat], groups[stat]
            if not rows then return base end
            local row = rows[1]
            row.Base = base
            local limit = BW.Config.Skills.Limits[stat] or math.huge
            row.Capped = 1 + row.Total / 100 >= limit
            row.Final = math.max(minimum, base * math.min(limit, 1 + row.Total / 100))
            row.Total = (row.Final / base - 1) * 100
            return row.Final
        end

        speed("RunSpeed", 7)
        speed("SlowWalkSpeed", 7)
        speed("LadderClimbSpeed", 1)
        speed("JumpPower", 1)
        local walk = speed("WalkSpeed", 7)
        if groups.WalkSpeed then
            local multiplier = movement.CrouchedWalkSpeed
            local row = { Stat = "CrouchedWalkSpeed", Percent = true, Sources = {}, Target = "Any", Condition = "Always" }
            row.Base, row.Final = movement.WalkSpeed * multiplier, walk * multiplier
            row.Total = includeSources(row, groups.WalkSpeed)
            groups.CrouchedWalkSpeed = { row }
        end
    end

    local function compareVitals(groups)
        -- Live HP and armor may be depleted or still reflect the previous spawn.
        local ply = LocalPlayer()
        local class = baseclass.Get(IsValid(ply) and player_manager.GetPlayerClass(ply) or "player_sandbox")
        local settings = BW.Config.Skills
        local function flat(stat, base, extra, limit)
            if not groups[stat] then return base end
            local row = groups[stat][1]
            row.Base = base
            row.Final = math.min(limit or math.huge, base + row.Total + includeSources(row, extra))
            row.Total = row.Final - base
            return row.Final
        end

        local capacity = flat("MaxArmor", class.MaxArmor)
        flat("SpawnHealth", class.MaxHealth, nil, math.max(class.MaxHealth, settings.Limits.Health))
        flat("SpawnArmor", class.StartArmor, nil, capacity)
        flat("ArmorReserve", settings.ArmorRecoveryCap, nil, capacity)
        flat("ArmorRegen", 0)
        flat("HealthRegen", 0)
        flat("SecondWind", 0, groups.HealthRegen)
        flat("KillHealth", 0)
        flat("MeleeKillHealth", 0, groups.KillHealth)
        flat("MeleeKillArmor", 0)
        if groups.RecoveryHaste then
            local row = groups.RecoveryHaste[1]
            row.Base = settings.RecoveryDelay
            row.Final = math.max(settings.MinRecoveryDelay, row.Base - row.Total)
            row.Total = row.Base - row.Final
        end
    end

    --- Checks whether a new rank may be limited when conditional bonuses overlap. Client only.
    ---@param ranks integer[] # Learned ranks before buying the next rank.
    ---@param node BWSkillNode # Selected skill being previewed.
    ---@return boolean limited # True when the current build may hit the corresponding skill limit.
    function MODULE:MayCap(ranks, node)
        local function rank(id)
            local skillNode = self.ByID[id]
            return (ranks[skillNode.Index] or 0) + (skillNode == node and 1 or 0)
        end
        local function gain(id)
            local n, r = self.ByID[id], rank(id)
            return 1 + (n.Values and (n.Values[r] or 0) or n.Value * r) / 100
        end
        local limits = BW.Config.Skills.Limits
        local id = node.ID
        if id == "advance" or id == "sprinter" or id == "escape" or id == "stride" or id == "relocation"
            or id == "overdrive" or id == "combat_rush" then
            return gain("advance") * gain("sprinter") * gain("escape") * gain("stride") * (rank("relocation") > 0 and 1.10 or 1)
                * gain("combat_rush") * (rank("overdrive") > 0 and 1.15 or 1) > limits.RunSpeed
        end
        if id == "demolition" or id == "shrapnel" or id == "weakness" then
            return gain("demolition") * gain("shrapnel") *
                (rank("weakness") >= 2 and 1.5 or rank("weakness") == 1 and 1.3 or 1) > limits.StructureDamage
        end
        if id == "reinforced" or id == "guard" or id == "cover" or id == "thick_skin" or id == "adaptation" then
            return (2 - gain("guard")) * (2 - gain("thick_skin")) * (2 - gain("adaptation")) < limits.IncomingPlayerDamage
        end
        local close = gain("point_blank") * gain("charge")
        local mark = rank("mark") >= 2 and 1.08 or 1
        if id == "heavy_hand" or id == "counter" or id == "combo" or id == "charge" or id == "point_blank" or id == "mark" then
            local combo = rank("combo") >= 2 and 1.25 or rank("combo") == 1 and 1.15 or 1
            if close * mark * gain("heavy_hand") * gain("counter") * combo > limits.PlayerDamage then return true end
        end
        if id == "last_mag" or id == "first_blood" or id == "long_shot" or id == "steady_aim" or id == "piercer"
            or id == "mark" or id == "charge" or id == "point_blank" then
            return math.max(close, gain("long_shot")) * gain("last_mag") * gain("first_blood")
                * gain("steady_aim") * gain("piercer") * mark > limits.PlayerDamage
        end
        return false
    end

    --- Combines purchased ranks with identical applicability, retaining each signed contribution. Client only.
    ---@param ranks integer[] # Confirmed ranks in the current snapshot, indexed by node.
    ---@param movement? table<string, number> # Server movement baselines. Omit to inspect modifiers without derived totals.
    ---@return table<string, table[]> groups # Rows by stat with signed contributions and optional base and final values.
    function MODULE:Summary(ranks, movement)
        local groups, lookup = {}, {}
        for i, node in ipairs(self.Nodes) do
            local rank = ranks[i] or 0
            if rank > 0 and not node.Mechanic then
                for _, rule in ipairs(modifiers(node.Bonuses, rank)) do
                    local target = rule.Targets and assert(targets[rule.Targets], node.ID) or "Any"
                    local condition = rule.When and assert(conditions[rule.When], node.ID) or "Always"
                    local factor = rule.Multiply
                    local key = rule.Stat .. "." .. target .. "." .. condition .. (factor and "%" or "")
                    local row = lookup[key]
                    if not row then
                        row = {
                            Stat = rule.Stat, Target = target, Condition = condition,
                            Percent = factor ~= nil, Sources = {}, Total = 0
                        }
                        lookup[key] = row
                        local rows = groups[rule.Stat] or {}
                        groups[rule.Stat] = rows
                        rows[#rows + 1] = row
                    end
                    local amount = factor and (factor - 1) * 100 or rule.Add
                    row.Sources[#row.Sources + 1] = { ID = node.ID, Amount = amount }
                    row.Total = factor and (100 + row.Total) * factor - 100 or row.Total + amount
                end
            end
        end
        if movement then
            compareMovement(groups, movement)
            compareVitals(groups)
            -- A weapon-independent example for each condition, before any other matching damage rows.
            for _, stat in ipairs({ "DamageDealt", "DamageTaken" }) do
                for _, row in ipairs(groups[stat] or {}) do
                    row.Base, row.Final = 100, 100 + row.Total
                end
            end
        end
        return groups
    end
end

--- Decodes the exact effect stored in each skill slot. Shared.
---@param saved table<string, string> # Permanent effects indexed by their source keys.
---@return integer[] ranks # Purchased rank by node index, zero for an absent grant.
function MODULE:ReadRanks(saved)
    local ranks = {}
    for i, node in ipairs(self.Nodes) do
        ranks[i] = node.Ranks[saved[node.Source]] or 0
    end
    return ranks
end

--- Sums cumulative costs rather than keeping a second, mutable balance. Shared.
---@param ranks integer[] # Learned ranks indexed by node.
---@param branch? table # Optional branch to total. Omit for all skills.
---@return integer points # Number of spent skill points in the requested selection.
function MODULE:Spent(ranks, branch)
    local total = 0
    for _, node in ipairs(branch and branch.Nodes or self.Nodes) do
        total = total + node.Totals[ranks[node.Index] or 0]
    end
    return total
end

--- Checks the passive investment for a new or previously purchased technique. Shared.
---@param node BWSkillNode # Technique whose own cost must not count towards its prerequisite.
---@param ranks integer[] # Learned ranks indexed by node.
---@return boolean eligible # True once the branch contains at least seven passive points.
function MODULE:Eligible(node, ranks)
    local branch = self.Branches[node.Branch]
    return self:Spent(ranks, branch) - node.Totals[ranks[node.Index] or 0] >= 7
end

--- Tests all prerequisite ranks independently of the current balance. Shared.
---@param node BWSkillNode # Requested node in the active skill tree.
---@param ranks integer[] # Current ranks in the same order as the tree.
---@return boolean available # False when at least one prerequisite is missing.
function MODULE:Unlocked(node, ranks)
    if node.Technique then
        local rank = ranks[node.Index] or 0
        local branch = self.Branches[node.Branch]
        if not self:Eligible(node, ranks) then return false end
        if rank == 0 then return true end
        if rank == 1 then return self:Spent(ranks, branch) >= 14 end
    end
    for _, parent in ipairs(node.Parents) do
        if (ranks[parent.Index] or 0) < node.Required then return false end
    end
    return true
end

--- Computes the price of refunding an entire build or one branch. Shared.
---@param spent integer # Total points in the chosen selection.
---@param level? integer # Current player level, omitted for a standard paid quote.
---@param branch? boolean # True for a single branch, otherwise a full reset.
---@param free? boolean # True when a balance revision entitles the player to a free full reset.
---@return integer price # Whole currency units due, zero for an eligible free reset.
function MODULE:ResetPrice(spent, level, branch, free)
    local config = BW.Config.Skills
    if level and level <= config.FreeThrough or free and not branch then return 0 end
    if branch then return config.BranchBase + spent * config.BranchPerPoint end
    return config.ResetBase + spent * config.ResetPerPoint
end

--- Builds rank lookups and dependency links once for both the UI and server checks. Shared. Returns nothing.
function MODULE:Init()
    self.Nodes, self.Catalog, self.ByID = {}, {}, {}
    local text = BW.Config.Text.Skills
    for branchID, group in ipairs(self.Branches) do
        assert(#group.Nodes == #rows and text.Branches[group.ID], "Invalid skill branch " .. group.ID)
        group.Total = 0
        for position, node in ipairs(group.Nodes) do
            assert(text.Names[node.ID] and text.Descriptions[node.ID], "Missing skill text " .. node.ID)
            node.Index, node.Source = #self.Nodes + 1, self.Prefix .. node.ID
            self.Nodes[node.Index], self.ByID[node.ID], node.Branch = node, node, branchID
            node.Row, node.Column = rows[position], columns[position]
            node.Parents, node.Required = {}, required[node.Row]
            for i, parent in ipairs(parents[position]) do node.Parents[i] = group.Nodes[parent] end
            node.Value, node.Costs = math.abs(node.Bonuses[1].Amount), costs[node.Row]
            node.Effects, node.Ranks, node.Totals = {}, {}, { [0] = 0 }
            for rank, cost in ipairs(node.Costs) do
                local id = node.Source .. "." .. rank
                node.Effects[rank], node.Ranks[id] = id, rank
                node.Totals[rank] = node.Totals[rank - 1] + cost
                group.Total = group.Total + cost
                if SERVER then
                    assert(not self.Catalog[id], "Duplicate skill " .. id)
                    self.Catalog[id] = modifiers(node.Bonuses, rank)
                end
            end
        end
    end
    assert(#self.Nodes < 160, "Skill IDs must fit below loadout opcodes")
end
