if SERVER then AddCSLuaFile() end

---@class BWHologram : ENT # Stationary, damageable decoy without player collision or inventory.
---@field origin? Vector # Exact activation position until the first server think outside player movement.
---@field facing Angle # Yaw at activation, independent of the player's later movement.
---@field pose number # Server animation sequence when the booster was used.
---@field phase number # Normalized animation cycle of the captured pose.
---@field poseParameters? table<integer, number> # Server pose values indexed from zero until the captured sequence is installed.
---@field dose table # Shared lifetime, also updated on renewal.
---@field SetPlayerColor fun(self: BWHologram, color: Vector) # Clothing tint read by the stock PlayerColor material proxy.
---@field GetHeldModel fun(self: BWHologram): string # World model at activation, empty for an unarmed player.
---@field SetHeldModel fun(self: BWHologram, path: string) # Sets the visual weapon without granting a weapon entity.
---@field GetHeldSkin fun(self: BWHologram): integer # Original world model skin index.
---@field SetHeldSkin fun(self: BWHologram, skin: integer) # Copies the active weapon skin at activation.
---@field GetOutfitA fun(self: BWHologram): string # First part of the frozen cosmetic selections.
---@field GetOutfitB fun(self: BWHologram): string # Second part, empty for smaller outfits.
---@field GetOutfitC fun(self: BWHologram): string # Final part, empty for smaller outfits.
---@field SetOutfitA fun(self: BWHologram, data: string) # Writes the initial bytes of the outfit.
---@field SetOutfitB fun(self: BWHologram, data: string) # Writes the middle bytes of a large outfit.
---@field SetOutfitC fun(self: BWHologram, data: string) # Writes the remaining bytes of a large outfit.
---@field held? CSEnt # Client-only weapon model owned by this copy.
---@field merged? boolean # True when the world model shares the player's skeleton.
---@field preparedSequence? integer # Client sequence whose initial bone transition has started.
---@field revealAt? number # Client game time when the initial sequence blend finishes.
---@field poseReady? boolean # True once the client can show the settled pose and its attachments.
---@field handAttachment? integer # Right-hand attachment for weapons without a shared skeleton.
---@field handBone? integer # Right hand bone used when the model lacks a hand attachment.
---@field retry? number # Earliest game time to retry a failed client weapon allocation.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = BW.Config.Text.Boosters.Hologram
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true
ENT.PhysgunDisabled = true
ENT.RenderGroup = RENDERGROUP_OPAQUE

--- Replicate the snapshot with the decoy, including to viewers entering its PVS later. Shared. Returns nothing.
function ENT:SetupDataTables()
    self:NetworkVar("Vector", 0, "PlayerColor")
    self:NetworkVar("String", 0, "HeldModel")
    self:NetworkVar("Int", 0, "HeldSkin")
    self:NetworkVar("String", 1, "OutfitA")
    self:NetworkVar("String", 2, "OutfitB")
    self:NetworkVar("String", 3, "OutfitC")
end

local function referencePose(ent, sequence)
    if sequence < 0 then return true end
    local name = ent:GetSequenceName(sequence):lower()
    return name == "reference" or name == "ragdoll" or name == "tpose" or name == "ref"
end

if CLIENT then
    ENT.HideBWInfo = true
    local mins, maxs = Vector(-96, -96, -24), Vector(96, 96, 112)

    local function preparePose(ent, sequence)
        ent.preparedSequence, ent.revealAt = nil, nil
        if referencePose(ent, sequence) then return end
        local info = ent:GetSequenceInfo(sequence)
        if not info then return end
        -- Source can report the new sequence while its bones still blend out of the bind pose.
        -- Start the blend off-screen, even when the viewer is looking away at spawn.
        ent:InvalidateBoneCache()
        ent:SetupBones()
        ent.preparedSequence = sequence
        ent.revealAt = CurTime() + (info.fadeintime or 0.2)
    end

    --- Keep the full silhouette visible even for player animations with tiny sequence bounds. Client only. Returns nothing.
    function ENT:Initialize()
        self:SetRenderBounds(mins, maxs)
        self:DrawShadow(false)
        preparePose(self, self:GetSequence())
    end

    local function drawWeapon(ent, flags)
        local model = ent.held
        if not model or not IsValid(model) then
            if ent.retry and ent.retry > CurTime() then return end
            local path = ent:GetHeldModel()
            if path == "" then return end
            local created = ClientsideModel(path)
            if not created or not IsValid(created) then
                ent.retry = CurTime() + 2
                BW.Log.warn("[Hologram] Cannot create weapon model", path)
                return
            end
            model = created
            ent.held, ent.merged = model, false
            model:SetNoDraw(true)
            model:SetSkin(ent:GetHeldSkin())
            model:SetupBones()
            -- Stock world models include the hand or weapon bone used by the player's hold type.
            for i = 0, model:GetBoneCount() - 1 do
                if ent:LookupBone(model:GetBoneName(i)) then
                    ent.merged = true
                    break
                end
            end
            if not ent.merged then
                ent.handAttachment = ent:LookupAttachment("anim_attachment_RH")
                ent.handBone = ent:LookupBone("ValveBiped.Bip01_R_Hand")
            end
        end
        if ent.merged then
            -- A client model can lose its parent while the decoy is outside the viewer's PVS.
            if model:GetParent() ~= ent then
                model:SetParent(ent)
                model:SetLocalPos(vector_origin)
                model:SetLocalAngles(angle_zero)
                model:AddEffects(EF_BONEMERGE)
                model:InvalidateBoneCache()
            end
        else
            local hand = (ent.handAttachment or 0) > 0 and ent:GetAttachment(ent.handAttachment)
            if hand then
                model:SetPos(hand.Pos)
                model:SetAngles(hand.Ang)
            else
                local bone = ent.handBone and ent:GetBoneMatrix(ent.handBone)
                if not bone then return end
                model:SetPos(bone:GetTranslation())
                model:SetAngles(bone:GetAngles())
            end
        end
        model:SetupBones()
        model:DrawModel(flags)
    end

    --- Wait for the captured pose before drawing any part of the decoy. Client only. Returns nothing.
    ---@param flags number # Studio flags passed through to the body and held weapon.
    function ENT:Draw(flags)
        if not self.poseReady then
            local sequence = self:GetSequence()
            if self.preparedSequence ~= sequence then preparePose(self, sequence) end
            if not self.revealAt or CurTime() <= self.revealAt then return end
            self:InvalidateBoneCache()
            self:SetupBones()
            self.poseReady = true
            self:DrawShadow(true)
        end
        self:DrawModel(flags)
        -- Copies already in the world during a Lua refresh may predate the snapshot data tables.
        if not self.GetHeldModel then return end
        drawWeapon(self, flags)
        local cosmetics = BW.Loader.Modules.cosmetics
        --- A projection survives a temporary reload of the wardrobe renderer.
        ---@cast cosmetics BWCosmetics, +nil
        if cosmetics then cosmetics:DrawHologram(self, flags) end
    end

    --- Release the manually drawn weapon. Cosmetic models use the wardrobe's EntityRemoved hook. Client only. Returns nothing.
    function ENT:OnRemove()
        if IsValid(self.held) then self.held:Remove() end
        self.held = nil
    end
    return
end

--- Freeze the active weapon, visible wardrobe and aim at the instant of use. Server only. Returns nothing.
---@param ply Player # Living consumer whose appearance is copied once.
---@param pitch number # Vertical eye angle in degrees captured alongside the body's yaw.
function ENT:CaptureAppearance(ply, pitch)
    self:SetPlayerColor(ply:GetPlayerColor())
    self:SetSkin(ply:GetSkin())
    for i = 0, ply:GetNumBodyGroups() - 1 do self:SetBodygroup(i, ply:GetBodygroup(i)) end
    local parameters = {}
    for i = 0, ply:GetNumPoseParameters() - 1 do parameters[i] = ply:GetPoseParameter(i) end
    -- The player's animation can lag behind the current view. Let the aim layer move the arms and weapon
    -- while the feet and collision box stay upright. Source's body_pitch uses the opposite sign.
    pitch = math.NormalizeAngle(pitch)
    local aim = ply:LookupPoseParameter("aim_pitch")
    if aim < 0 then
        aim = ply:LookupPoseParameter("body_pitch")
        pitch = -pitch
    end
    if aim >= 0 then parameters[aim] = math.Clamp(pitch, ply:GetPoseParameterRange(aim)) end
    self.poseParameters = parameters
    if referencePose(ply, self.pose) then
        local activity = ply:TranslateWeaponActivity(ACT_MP_STAND_IDLE)
        local idle = ply:SelectWeightedSequence(activity)
        if idle < 0 then idle = ply:SelectWeightedSequence(ACT_HL2MP_IDLE) end
        if idle < 0 then idle = ply:LookupSequence("idle_all_01") end
        if idle >= 0 then self.pose, self.phase = idle, 0 end
    end

    local gun = ply:GetActiveWeapon()
    -- The BaseWars hands SWEP inherits a revolver model but hides it in DrawWorldModel.
    if IsValid(gun) and gun:GetClass() ~= "hands" then
        local path = gun:GetWeaponWorldModel()
        if path and path ~= "" then
            self:SetHeldModel(path)
            self:SetHeldSkin(gun:GetSkin())
        end
    end

    local cosmetics = BW.Loader.Modules.cosmetics
    --- Cosmetics may be absent during a module reload.
    ---@cast cosmetics BWCosmetics, +nil
    if not cosmetics then return end
    -- Each data-table string holds 511 bytes. Split only the assembled ASCII selection list.
    local outfit = cosmetics:CaptureOutfit(ply, 3 * 511)
    if outfit ~= "" then self:SetOutfitA(outfit:sub(1, 511)) end
    if #outfit > 511 then self:SetOutfitB(outfit:sub(512, 1022)) end
    if #outfit > 1022 then self:SetOutfitC(outfit:sub(1023)) end
end

--- Allow shots to hit the copy while players can walk through it. Server only. Returns nothing.
function ENT:Initialize()
    -- SetModel needs a tick before ResetSequence. Never transmit the intervening reference pose.
    self:SetNoDraw(true)
    self:SetMoveType(MOVETYPE_NONE)
    self:SetSolid(SOLID_OBB)
    self:SetCollisionGroup(COLLISION_GROUP_DEBRIS_TRIGGER)
    self:SetHealth(1)
    self:NextThink(CurTime())
end

--- Defer sequence selection until the model is ready. Server only.
---@return boolean scheduled # True prevents repeated pose updates while the booster owns the decoy.
function ENT:Think()
    if not self.dose or self.dose.expires <= CurTime() then
        self:Remove()
        return true
    end
    -- SetPos can be ignored during the use command. An oriented box also preserves the captured yaw.
    if self.origin then
        self:SetPos(self.origin)
        self:SetAngles(self.facing)
        self.origin = nil
        self:ResetSequence(self.pose)
        self:SetCycle(self.phase)
        self:SetPlaybackRate(0)
        if self.poseParameters then
            for id, value in pairs(self.poseParameters) do self:SetPoseParameter(id, value) end
            self.poseParameters = nil
        end
        -- The client invalidates its bone cache in Draw once it receives this pose.
        self:SetNoDraw(false)
    end
    self:NextThink(self.dose.expires)
    return true
end

--- A single positive hit reveals the projection. Server only. Returns nothing.
---@param info CTakeDamageInfo # Final damage after server vetoes.
function ENT:OnTakeDamage(info)
    if info:GetDamage() > 0 then self:Remove() end
end
