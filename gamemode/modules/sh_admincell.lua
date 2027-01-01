local MODULE = MODULE
MODULE.Name = "Jail Cell"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "adminjail" } or {}

local movement = bit.bor(IN_FORWARD, IN_BACK, IN_MOVELEFT, IN_MOVERIGHT, IN_LEFT, IN_RIGHT,
    IN_JUMP, IN_DUCK, IN_SPEED, IN_WALK, IN_RUN, IN_SCORE)

-- Physical panels stop normal movement. These bounds also catch forced movement and teleports.
local function constrain(_, ply, mv)
    if not BW.IsJailed(ply) or not ply:Alive() then return end
    local center = SERVER and BW.Loader.Modules.adminjail.Active[ply].origin or ply:GetNWVector("bw_JailOrigin")
    local pos = mv:GetOrigin()
    if math.abs(pos.x - center.x) < 31 and math.abs(pos.y - center.y) < 52
        and pos.z >= center.z - 2 and pos.z < center.z + 104 then return end
    mv:SetOrigin(center)
    mv:SetVelocity(vector_origin)
end

--- Predicts the same movement bounds and input restrictions on both realms. Returns nothing.
function MODULE:Init()
    if not BW.Config.Admin.Enabled then return end
    self:Hook("StartCommand", function(_, ply, cmd)
        if not BW.IsJailed(ply) or not ply:Alive() then return end
        cmd:SetButtons(bit.band(cmd:GetButtons(), movement))
        cmd:SetImpulse(0)
    end)
    self:Hook("SetupMove", constrain)
    self:Hook("FinishMove", constrain)
end
