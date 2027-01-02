-- Garry's Mod supplies these bindings at runtime. Keep unknown globals visible.
std = "luajit"
globals = { "BW", "GM", "ENT", "SWEP", "EFFECT" }
read_globals = {
    "ACT_GESTURE_RANGE_ATTACK_SMG1", "ACT_GESTURE_RELOAD_SMG1", "ACT_GMOD_IN_CHAT", "ACT_HL2MP_IDLE",
    "ACT_HL2MP_RUN", "ACT_IDLE_SMG1", "ACT_MP_STAND_IDLE", "ACT_RUN_RIFLE", "ACT_VM_DRAW",
    "ACT_VM_PRIMARYATTACK", "AddCSLuaFile", "Angle", "angle_zero", "baseclass", "BONE_USED_BY_VERTEX_LOD0",
    "BOX_FRONT", "BOX_RIGHT", "BOX_TOP", "BUTTON_CODE_LAST", "cam", "CHAN_AUTO", "CHAN_ITEM", "chat",
    "cleanup", "CLIENT", "ClientsideModel", "COLLISION_GROUP_DEBRIS", "COLLISION_GROUP_DEBRIS_TRIGGER",
    "COLLISION_GROUP_PROJECTILE", "COLLISION_GROUP_WEAPON", "COLLISION_GROUP_WORLD", "Color", "ColorAlpha",
    "CompileFile", "concommand", "constraint", "CONTENTS_GRATE", "CONTENTS_SOLID", "CONTENTS_TRANSLUCENT",
    "CONTENTS_WATER", "CONTENTS_WINDOW", "ConVarExists", "CreateClientConVar", "CreateMaterial",
    "CreateSound", "CurTime", "cvars", "DamageInfo", "DeriveGamemode", "Derma_Query",
    "Derma_StringRequest", "DermaMenu", "DisableClipping", "DMG_BLAST", "DMG_BUCKSHOT", "DMG_BULLET",
    "DMG_BURN", "DMG_CLUB", "DMG_CRUSH", "DMG_DROWN", "DMG_ENERGYBEAM", "DMG_FALL", "DMG_GENERIC",
    "DMG_NERVEGAS", "DMG_POISON", "DMG_RADIATION", "DMG_SHOCK", "DMG_SLASH", "DMG_SLOWBURN", "draw",
    "DrawColorModify", "EF_BONEMERGE", "EF_NOSHADOW", "EF_PARENT_ANIMATES", "EffectData", "EmitSound",
    "engine", "Entity", "ents", "ErrorNoHaltWithStack", "EyeAngles", "EyePos", "FCVAR_DONTRECORD",
    "FCVAR_UNLOGGED", "file", "FILL", "FindMetaTable", "FL_NOTARGET", "FrameNumber", "FrameTime",
    "g_ContextMenu", "g_SkyPaint", "g_SpawnMenu", "game", "gameevent", "gamemode", "GAMEMODE",
    "GESTURE_SLOT_VCD", "GetConVar", "GetConVarNumber", "GetGlobalBool", "GetHostName",
    "GMOD_CHANNEL_STOPPED", "gui", "halo", "HITGROUP_HEAD", "hook", "HUD_PRINTCONSOLE", "IN_ATTACK",
    "IN_ATTACK2", "IN_BACK", "IN_DUCK", "IN_FORWARD", "IN_JUMP", "IN_LEFT", "IN_MOVELEFT", "IN_MOVERIGHT",
    "IN_RELOAD", "IN_RIGHT", "IN_RUN", "IN_SCORE", "IN_SPEED", "IN_USE", "IN_WALK", "include", "input",
    "isangle", "IsColor", "isentity", "IsFirstTimePredicted", "IsValid", "isvector", "KEY_DOWN",
    "KEY_ESCAPE", "KEY_F4", "KEY_LALT", "KEY_LSHIFT", "KEY_NONE", "KEY_RSHIFT", "KEY_TAB", "KEY_UP",
    "language", "Lerp", "LerpAngle", "LerpVector", "list", "LocalPlayer", "LocalToWorld", "MakeProp",
    "MASK_PLAYERSOLID", "MASK_PLAYERSOLID_BRUSHONLY", "MASK_SHOT", "MASK_SOLID", "MASK_SOLID_BRUSHONLY",
    "MASK_VISIBLE", "Material", "MATERIAL_FOG_LINEAR", "Matrix", "MODULE", "MOUSE_LEFT", "MOUSE_RIGHT",
    "MOVETYPE_NOCLIP", "MOVETYPE_NONE", "MOVETYPE_VPHYSICS", "MOVETYPE_WALK", "MsgC", "navmesh", "net",
    "notification", "NOTIFY_CLEANUP", "NOTIFY_ERROR", "NOTIFY_GENERIC", "NOTIFY_HINT", "NOTIFY_UNDO",
    "NULL", "OBS_MODE_CHASE", "OBS_MODE_IN_EYE", "OBS_MODE_NONE", "ParticleEmitter", "Path", "player",
    "Player", "PLAYER_ATTACK1", "player_manager", "properties", "RealFrameTime", "RealTime",
    "RecipientFilter", "render", "RENDERGROUP_BOTH", "RENDERGROUP_OPAQUE", "RENDERGROUP_TRANSLUCENT",
    "RENDERMODE_TRANSCOLOR", "resource", "RIGHT", "RunConsoleCommand", "SafeRemoveEntityDelayed",
    "SCREENFADE", "ScrH", "scripted_ents", "ScrW", "SERVER", "SetClipboardText", "SetGlobalBool",
    "SIMPLE_USE", "SNDLVL_NONE", "SOLID_NONE", "SOLID_OBB", "SOLID_VPHYSICS", "SortedPairs", "sound",
    "spawnmenu", "sql", "steamworks", "STENCIL_ALWAYS", "STENCIL_EQUAL", "STENCIL_KEEP", "STENCIL_NEVER",
    "STENCIL_NOTEQUAL", "STENCIL_REPLACE", "STENCIL_ZERO", "STUDIO_SHADOWDEPTHTEXTURE",
    "STUDIO_SSAODEPTHTEXTURE", "surface", "system", "SysTime", "team", "TEAM_SPECTATOR", "TEAM_UNASSIGNED",
    "TEXT_ALIGN_CENTER", "TEXT_ALIGN_LEFT", "TEXT_ALIGN_RIGHT", "TEXT_ALIGN_TOP", "TEXT_FILTER_CHAT",
    "TEXT_FILTER_GAME_CONTENT", "timer", "TOP", "undo", "utf8", "util", "Vector", "vector_origin",
    "vector_up", "VectorRand", "vgui", "weapons", "WorldToLocal",
}
files["gamemode/sh_declarations.lua"].globals = { "MODULE", "MakeProp" }

-- GMod extends the standard libraries and mutates engine tables. Check globals,
-- not the vanilla Lua field lists. CI reports unused locals as warnings.
only = { "11", "121", "211", "213" }
codes = true
color = false
formatter = "plain"
