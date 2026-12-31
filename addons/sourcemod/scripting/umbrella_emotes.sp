#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <clientprefs>
#include <multicolors>
#include <fnemotes>

#undef REQUIRE_PLUGIN
#include <adminmenu>
#define REQUIRE_PLUGIN

#define PLUGIN_VERSION "1.1.0"

#define MODEL "models/umbrella_emotes/umbrella_emotes_v110.mdl"
#define SOUND_DIR "umbrella_emotes/"
#define SOUND_CHANNEL SNDCHAN_STATIC

#define FSOLID_NOT_SOLID 4
#define EFL_KILLME (1 << 0)
#define EF_BONEMERGE 1
#define EF_NODRAW 32
#define EF_BONEMERGE_FASTCULL 128

// CS:S draws the crosshair inside the weapon HUD element, which hides with bit 0. Bit 8 is the generic crosshair bit.
#define HIDEHUD_AIM ((1 << 0) | (1 << 8))

#define OBS_MODE_NONE 0
#define OBS_MODE_DEATHCAM 1
#define OBS_MODE_IN_EYE 4
#define OBS_MODE_CHASE 5

#define VIEW_HEIGHT 64.0
#define MOVED_DISTANCE 1.0
#define CHECK_INTERVAL 0.1
#define MAX_WEAPONS 48
#define RESEND_DELAY 0.1	// Seconds: the client must be back in first person
#define RESEND_TIME 0.2	// Seconds: enough for one update at low rates
#define COOKIES_WAIT 5.0	// Seconds: without an answer from the database, the player hears the music

// How far moving brushes are searched, and how many ticks ahead they are expected to arrive.
#define TRAP_RANGE 128.0
#define TRAP_TICKS 3

#define STOP_BUTTONS (IN_JUMP | IN_DUCK | IN_ATTACK | IN_ATTACK2 | IN_RELOAD | IN_USE)

#include "umbrella_emotes/list.inc"

enum StartResult
{
	Start_Ok,
	Start_Disabled,
	Start_Map,
	Start_When,
	Start_Dead,
	Start_Cooldown,
	Start_Ducked,
	Start_Air,
	Start_Frozen,
	Start_Bomb,
	Start_Blocked,
	Start_Failed
}

static const char g_sReasons[StartResult][] =
{
	"",
	"Disabled",
	"Not on this map",
	"Not now",
	"Must be alive",
	"Cooldown",
	"Must stand up",
	"Must be on ground",
	"Cannot move",
	"Bomb in use",
	"Blocked",
	"Failed"
};

ConVar g_cvEnabled;
ConVar g_cvMaps;
ConVar g_cvWhen;
ConVar g_cvCooldown;
ConVar g_cvSounds;
ConVar g_cvVolume;
ConVar g_cvSoundLevel;
ConVar g_cvCameraHeight;
ConVar g_cvRestoreView;
ConVar g_cvGestureFlag;
ConVar g_cvDanceFlag;
ConVar g_cvForceCamera;
ConVar g_cvResend;

Cookie g_hMuteCookie;
TopMenu g_hTopMenu;

GlobalForward g_fwdPre;
GlobalForward g_fwdStart;
GlobalForward g_fwdEnd;

bool g_bLate;
bool g_bMapAllowed;
bool g_bRoundOver;
int g_iDancers;

int g_iAccess[2];	// Flags needed for dances [0] and gestures [1]. 0 = everyone
bool g_bSound[EMOTE_COUNT];	// The sound file is installed
bool g_bSoundAlternative;

bool g_bMuted[MAXPLAYERS + 1];
bool g_bLoaded[MAXPLAYERS + 1];	// Finished loading: sounds sent before that are lost
bool g_bReady[MAXPLAYERS + 1];	// Loaded, and it is known if he muted the music
bool g_bAnswered[MAXPLAYERS + 1];	// His saved preference arrived
bool g_bChosen[MAXPLAYERS + 1];	// Muted or unmuted the music before that
bool g_bHears[MAXPLAYERS + 1];	// The music is being sent to him
bool g_bKeepHeld[MAXPLAYERS + 1];	// Frozen by an admin: the end of the dance does not give the movement back
int g_iButtons[MAXPLAYERS + 1];	// Keys really held, also the ones hidden from the game during a dance
float g_fLastStart[MAXPLAYERS + 1];
float g_fResend[MAXPLAYERS + 1];	// When the weapons stop being sent to the player after a dance

// State of the current dance. g_iEmote is -1 when the client is not dancing.
int g_iEmote[MAXPLAYERS + 1] = { -1, ... };
int g_iProp[MAXPLAYERS + 1] = { INVALID_ENT_REFERENCE, ... };
int g_iAnimsLeft[MAXPLAYERS + 1];
int g_iEffects[MAXPLAYERS + 1];
int g_iHud[MAXPLAYERS + 1];
int g_iHeld[MAXPLAYERS + 1];
int g_iGround[MAXPLAYERS + 1];
int g_iGroundRef[MAXPLAYERS + 1];
int g_iHealth[MAXPLAYERS + 1];
int g_iHidden[MAXPLAYERS + 1][MAX_WEAPONS];
int g_iHiddenCount[MAXPLAYERS + 1];
// Camera to give back after the dance: the one before it, or the last one that another plugin set meanwhile.
int g_iCameraMode[MAXPLAYERS + 1];
int g_iCameraTarget[MAXPLAYERS + 1];	// Reference, or 0 or -1 as they are
int g_iCameraDraw[MAXPLAYERS + 1];
int g_iCameraFov[MAXPLAYERS + 1];
int g_iLastFov[MAXPLAYERS + 1];
float g_vView[MAXPLAYERS + 1][3];	// Where he was looking before the dance
bool g_bView[MAXPLAYERS + 1];	// It has to be given back
bool g_bChanging[MAXPLAYERS + 1];	// Another dance starts right after this one: the camera stays where it is
float g_vOrigin[MAXPLAYERS + 1][3];
float g_vGround[MAXPLAYERS + 1][3];
float g_vGroundAngles[MAXPLAYERS + 1][3];
float g_fNextCheck[MAXPLAYERS + 1];
char g_sSound[MAXPLAYERS + 1][PLATFORM_MAX_PATH];

// Spectators moved from first person to chase camera, and the dancer they were watching.
int g_iWatching[MAXPLAYERS + 1];

int g_iAdminTarget[MAXPLAYERS + 1];

bool g_bTrap;

public Plugin myinfo =
{
	name = "Umbrella Emotes",
	author = "Ayrton09",
	description = "Dances and gestures with a corrected model, music and third person camera",
	version = PLUGIN_VERSION,
	url = "https://github.com/Ayrton09"
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	if (GetEngineVersion() != Engine_CSS)
	{
		strcopy(error, err_max, "This plugin only supports Counter-Strike: Source.");
		return APLRes_Failure;
	}

	CreateNative("fnemotes_IsClientEmoting", Native_IsClientEmoting);
	RegPluginLibrary("fnemotes");
	g_bLate = late;
	return APLRes_Success;
}

public void OnPluginStart()
{
	LoadTranslations("common.phrases");
	LoadTranslations("umbrella_emotes.phrases");

	CreateConVar("sm_emotes_version", PLUGIN_VERSION, "Umbrella Emotes version.", FCVAR_NOTIFY | FCVAR_DONTRECORD);
	g_cvEnabled = CreateConVar("sm_emotes_enabled", "1", "Enable the plugin. 0 stops every dance.", _, true, 0.0, true, 1.0);
	g_cvMaps = CreateConVar("sm_emotes_maps", "mg_,surf_,bhop_,xc_,deathrun_", "Only allow dances on maps starting with these prefixes, separated by commas. Empty = all maps. Changes apply on the next map.");
	g_cvWhen = CreateConVar("sm_emotes_when", "0", "When players can dance. 0 = always, 1 = only during freeze time and after the round ends.", _, true, 0.0, true, 1.0);
	g_cvCooldown = CreateConVar("sm_emotes_cooldown", "4.0", "Seconds between two dances of the same player. 0 = no cooldown.", _, true, 0.0);
	// Not written to the config, which runs late and would undo what the config of a map sets.
	g_cvSounds = CreateConVar("sm_emotes_sounds", "1", "Play the music and sounds. Goes back to 1 on every map, so the config of a map can turn them off.", FCVAR_DONTRECORD, true, 0.0, true, 1.0);
	g_cvVolume = CreateConVar("sm_emotes_soundvolume", "0.4", "Volume of the music and sounds.", _, true, 0.0, true, 1.0);
	g_cvSoundLevel = CreateConVar("sm_emotes_soundlevel", "75", "How far the music and sounds are heard, in decibels. Higher = farther. 60 = only very close.", _, true, 50.0, true, 100.0);
	g_cvCameraHeight = CreateConVar("sm_emotes_camera_height", "56", "Height of the third person camera above the floor.", _, true, 16.0, true, 104.0);
	g_cvRestoreView = CreateConVar("sm_emotes_restore_view", "1", "After a dance the player looks again where he was looking when it started. 0 = he looks where he left the camera.", _, true, 0.0, true, 1.0);
	g_cvGestureFlag = CreateConVar("sm_emotes_admin_flag_menu", "", "Admin flags needed for gestures. Empty = everyone.");
	g_cvDanceFlag = CreateConVar("sm_dances_admin_flag_menu", "", "Admin flags needed for dances. Empty = everyone.");
	// Outlives the plugin: tells the next load who was dancing when it was unloaded.
	g_cvResend = CreateConVar("sm_emotes_resend", "", "Internal use.", FCVAR_DONTRECORD | FCVAR_HIDDEN);
	AutoExecConfig(true, "umbrella_emotes");

	g_cvEnabled.AddChangeHook(OnEnabledChanged);
	g_cvCameraHeight.AddChangeHook(OnCameraHeightChanged);
	g_cvWhen.AddChangeHook(OnWhenChanged);
	g_cvSounds.AddChangeHook(OnSoundsChanged);
	g_cvDanceFlag.AddChangeHook(OnFlagsChanged);
	g_cvGestureFlag.AddChangeHook(OnFlagsChanged);
	ReadAccess(g_cvDanceFlag);
	ReadAccess(g_cvGestureFlag);
	g_cvForceCamera = FindConVar("mp_forcecamera");

	RegConsoleCmd("sm_emotes", Command_Emotes, "Opens the dance menu, or starts a dance by name.");
	RegConsoleCmd("sm_emote", Command_Emotes, "Opens the dance menu, or starts a dance by name.");
	RegConsoleCmd("sm_dances", Command_Emotes, "Opens the dance menu, or starts a dance by name.");
	RegConsoleCmd("sm_dance", Command_Emotes, "Opens the dance menu, or starts a dance by name.");
	RegAdminCmd("sm_setemote", Command_SetEmote, ADMFLAG_GENERIC, "sm_setemote <#userid|name> [dance name or number]");
	RegAdminCmd("sm_setemotes", Command_SetEmote, ADMFLAG_GENERIC, "sm_setemotes <#userid|name> [dance name or number]");
	RegAdminCmd("sm_setdance", Command_SetEmote, ADMFLAG_GENERIC, "sm_setdance <#userid|name> [dance name or number]");
	RegAdminCmd("sm_setdances", Command_SetEmote, ADMFLAG_GENERIC, "sm_setdances <#userid|name> [dance name or number]");

	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEvent("round_freeze_end", Event_FreezeEnd, EventHookMode_PostNoCopy);
	HookEvent("player_death", Event_StopPlayer, EventHookMode_Pre);
	HookEvent("player_team", Event_StopPlayer, EventHookMode_Pre);

	static const char stopCommands[][] = { "buy", "autobuy", "rebuy", "buyammo1", "buyammo2", "drop", "kill", "explode", "spectate", "jointeam", "joinclass" };
	for (int i = 0; i < sizeof(stopCommands); i++)
	{
		AddCommandListener(Listener_Stop, stopCommands[i]);
	}

	// The dance camera is an observer camera: these would switch it, and "use" would switch weapons.
	static const char blockedCommands[][] = { "spec_mode", "spec_next", "spec_prev", "spec_player", "use" };
	for (int i = 0; i < sizeof(blockedCommands); i++)
	{
		AddCommandListener(Listener_Block, blockedCommands[i]);
	}

	g_hMuteCookie = new Cookie("umbrella_emotes_mute", "Mute the music of the dances", CookieAccess_Private);

	g_fwdPre = new GlobalForward("fnemotes_OnEmote_Pre", ET_Event, Param_Cell);
	g_fwdStart = new GlobalForward("fnemotes_OnEmote", ET_Ignore, Param_Cell);
	g_fwdEnd = new GlobalForward("fnemotes_OnEmoteEnd", ET_Ignore, Param_Cell);

	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && AreClientCookiesCached(i))
		{
			OnClientCookiesCached(i);
		}
	}

	TopMenu topmenu;
	if (LibraryExists("adminmenu") && (topmenu = GetAdminTopMenu()) != null)
	{
		OnAdminMenuReady(topmenu);
	}

	// Loaded in the middle of a map.
	int trigger = -1;
	while ((trigger = FindEntityByClassname(trigger, "trigger_teleport")) != -1)
	{
		OnEntityCreated(trigger, "trigger_teleport");
	}

	if (g_bLate)
	{
		ResendUnloaded();
	}
}

public void OnPluginEnd()
{
	g_bMapAllowed = false;
	SaveUnloaded();
	StopAll();
}

// ---------------------------------------------------------------------------------------------------------------------
// Map
// ---------------------------------------------------------------------------------------------------------------------

public void OnMapStart()
{
	g_bMapAllowed = false;
	g_bRoundOver = false;

	// Game time starts over on every map.
	for (int i = 1; i <= MaxClients; i++)
	{
		g_fLastStart[i] = 0.0;
	}
}

public void OnConfigsExecuted()
{
	// Runs again on every config reload, but the downloads can only be decided once per map.
	if (g_bMapAllowed || !IsMapAllowed())
	{
		return;
	}

	static const char modelFiles[][] = { MODEL, "models/umbrella_emotes/umbrella_emotes_v110.vvd", "models/umbrella_emotes/umbrella_emotes_v110.dx90.vtx" };
	for (int i = 0; i < sizeof(modelFiles); i++)
	{
		if (!FileExists(modelFiles[i], true))
		{
			LogError("Dances are off: %s is missing. Install the models and sound folders of the release.", modelFiles[i]);
			return;
		}
	}
	if (!PrecacheModel(MODEL, true))
	{
		LogError("Dances are off: the game could not load %s.", MODEL);
		return;
	}

	g_bMapAllowed = true;
	for (int i = 0; i < sizeof(modelFiles); i++)
	{
		AddFileToDownloadsTable(modelFiles[i]);
	}
	for (int i = 0; i < EMOTE_COUNT; i++)
	{
		g_bSound[i] = g_sEmotes[i][Emote_Sound][0] && AddSound(g_sEmotes[i][Emote_Sound]);
	}
	g_bSoundAlternative = AddSound(SOUND_DANCE_MOVES_2);
}

public void OnMapEnd()
{
	g_bMapAllowed = false;
	StopAll();
	g_cvSounds.RestoreDefault();
}

bool AddSound(const char[] file)
{
	char path[PLATFORM_MAX_PATH];
	FormatEx(path, sizeof(path), "sound/%s%s", SOUND_DIR, file);
	if (!FileExists(path, true))
	{
		LogError("%s is missing: its dance will have no sound.", path);
		return false;
	}
	AddFileToDownloadsTable(path);
	GetSoundPath(file, path, sizeof(path));
	return PrecacheSound(path, true);
}

// The leading * streams the file from disk.
void GetSoundPath(const char[] file, char[] path, int maxlen)
{
	FormatEx(path, maxlen, "*%s%s", SOUND_DIR, file);
}

bool IsMapAllowed()
{
	char list[512];
	g_cvMaps.GetString(list, sizeof(list));
	TrimString(list);
	if (!list[0])
	{
		return true;
	}

	char map[PLATFORM_MAX_PATH], prefixes[32][64];
	GetCurrentMap(map, sizeof(map));
	int count = ExplodeString(list, ",", prefixes, sizeof(prefixes), sizeof(prefixes[]));
	for (int i = 0; i < count; i++)
	{
		TrimString(prefixes[i]);
		if (prefixes[i][0] && strncmp(map, prefixes[i], strlen(prefixes[i]), false) == 0)
		{
			return true;
		}
	}
	return false;
}

void OnEnabledChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (!convar.BoolValue)
	{
		StopAll();
	}
}

void OnWhenChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (!IsTimeAllowed())
	{
		StopAll();
	}
}

void OnSoundsChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!convar.BoolValue)
		{
			StopMusic(i);
		}
		else if (g_iEmote[i] != -1 && !g_sSound[i][0] && g_sEmotes[g_iEmote[i]][Emote_Loop][0])
		{
			StartMusic(i, g_iEmote[i]);
		}
	}
}

void OnFlagsChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	ReadAccess(convar);
}

void ReadAccess(ConVar convar)
{
	char flags[256];
	convar.GetString(flags, sizeof(flags));
	bool cut = strlen(flags) == sizeof(flags) - 1;
	TrimString(flags);

	int read, needed = ReadFlagString(flags, read);
	if (cut || read != strlen(flags))
	{
		char name[64];
		convar.GetName(name, sizeof(name));
		LogError("%s has invalid admin flags (\"%s\"): only root admins have access until it is fixed.", name, flags);
		needed = ADMFLAG_ROOT;
	}
	g_iAccess[view_as<int>(convar == g_cvGestureFlag)] = needed;
}

void OnCameraHeightChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (g_iEmote[i] != -1)
		{
			SetCameraHeight(EntRefToEntIndex(g_iProp[i]));
		}
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// Clients
// ---------------------------------------------------------------------------------------------------------------------

public void OnClientConnected(int client)
{
	g_bMuted[client] = false;
	g_bLoaded[client] = false;
	g_bReady[client] = false;
	g_bAnswered[client] = false;
	g_bChosen[client] = false;
	g_bHears[client] = false;
	g_bKeepHeld[client] = false;
	g_iButtons[client] = 0;
	g_fLastStart[client] = 0.0;
	g_fResend[client] = 0.0;
	g_iWatching[client] = 0;
}

public void OnClientCookiesCached(int client)
{
	g_bAnswered[client] = true;
	if (g_bChosen[client])
	{
		// What he just chose is newer than what was saved.
		g_hMuteCookie.Set(client, g_bMuted[client] ? "1" : "0");
		return;
	}

	char value[4];
	g_hMuteCookie.Get(client, value, sizeof(value));
	g_bMuted[client] = StrEqual(value, "1");
	if (g_bLoaded[client])
	{
		SetReady(client);
	}
}

void SetReady(int client)
{
	g_bReady[client] = true;
	UpdateListener(client);
}

// Only way to start or stop sending the music to a player, so he never gets the same music twice.
void UpdateListener(int client)
{
	bool hears = g_bReady[client] && !g_bMuted[client];
	if (hears != g_bHears[client])
	{
		g_bHears[client] = hears;
		SendMusic(client, hears);
	}
}

Action Timer_NoCookies(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (client && IsClientInGame(client) && !g_bReady[client])
	{
		SetReady(client);
	}
	return Plugin_Stop;
}

public void OnClientDisconnect(int client)
{
	StopDance(client);
	g_bView[client] = false;
}

// ---------------------------------------------------------------------------------------------------------------------
// Starting a dance
// ---------------------------------------------------------------------------------------------------------------------

/**
 * Only way to start a dance. Everything is checked before the current dance is touched, so a rejected change keeps it.
 *
 * @param forced    Set by an admin: skips the cooldown.
 */
StartResult StartDance(int client, int emote, bool forced = false)
{
	// Whoever holds him, for example a mirror camera, can release him in the forward. It is checked again after it.
	StartResult result = CanStart(client, forced, true);
	if (result != Start_Ok)
	{
		return result;
	}

	Action action = Plugin_Continue;
	Call_StartForward(g_fwdPre);
	Call_PushCell(client);
	Call_Finish(action);
	if (action != Plugin_Continue)
	{
		return Start_Blocked;
	}

	// Forwards can do anything: kick, kill or freeze the player, or make him dance.
	if (!IsClientInGame(client))
	{
		return Start_Failed;
	}
	if ((result = CanStart(client, forced)) != Start_Ok)
	{
		return result;
	}

	// Before the current dance is stopped, so it goes on if this fails.
	int prop = CreateProp(client, emote);
	if (prop == -1 || IsBeingDeleted(prop))
	{
		return Start_Failed;
	}

	g_bChanging[client] = true;
	StopDance(client);
	g_bChanging[client] = false;
	if (!IsClientInGame(client) || g_iEmote[client] != -1)
	{
		RemoveEntity(prop);
		return Start_Blocked;
	}
	if ((result = CanStart(client, forced)) != Start_Ok)
	{
		RemoveEntity(prop);
		RestoreView(client);
		return result;
	}

	// Another plugin can also delete it when the previous dance ends.
	if (IsBeingDeleted(prop))
	{
		RestoreView(client);
		return Start_Failed;
	}

	bool intro = g_sEmotes[emote][Emote_Intro][0] != '\0';
	GetClientAbsOrigin(client, g_vOrigin[client]);
	TeleportEntity(prop, g_vOrigin[client], NULL_VECTOR, NULL_VECTOR);

	g_iEmote[client] = emote;
	g_iProp[client] = EntIndexToEntRef(prop);
	g_iDancers++;
	g_fLastStart[client] = GetGameTime();
	g_fNextCheck[client] = 0.0;
	g_iHeld[client] = g_iButtons[client] | GetClientButtons(client);
	g_iHiddenCount[client] = 0;
	g_iHealth[client] = GetClientHealth(client);
	g_iGround[client] = GetEntPropEnt(client, Prop_Data, "m_hGroundEntity");
	if (g_iGround[client] > 0)
	{
		g_iGroundRef[client] = EntIndexToEntRef(g_iGround[client]);
		GetEntPropVector(g_iGround[client], Prop_Data, "m_vecAbsOrigin", g_vGround[client]);
		GetEntPropVector(g_iGround[client], Prop_Data, "m_angAbsRotation", g_vGroundAngles[client]);
	}

	SaveView(client);
	SaveCamera(client);
	CancelWeaponAction(client);
	AttachPlayer(client, prop);
	StartCamera(client);

	// A looping animation never fires this output. With an intro it fires once for each part.
	g_iAnimsLeft[client] = intro ? 2 : 1;
	HookSingleEntityOutput(prop, "OnAnimationDone", Output_AnimationDone);
	SetVariantString(g_sEmotes[emote][intro ? Emote_Intro : Emote_Anim]);
	AcceptEntityInput(prop, "SetAnimation");

	StartMusic(client, emote);

	Call_StartForward(g_fwdStart);
	Call_PushCell(client);
	Call_Finish();
	return Start_Ok;
}

// The game keeps a deleted entity until the end of the frame, but a player attached to it by then would be sent to the
// center of the map.
bool IsBeingDeleted(int entity)
{
	return !IsValidEntity(entity) || (GetEntProp(entity, Prop_Data, "m_iEFlags") & EFL_KILLME) != 0;
}

int CreateProp(int client, int emote)
{
	int prop = CreateEntityByName("prop_dynamic");
	if (prop == -1)
	{
		return -1;
	}

	float origin[3], angles[3];
	GetClientAbsOrigin(client, origin);
	GetView(client, angles);
	if (g_bView[client] && g_cvRestoreView.BoolValue && !WasMoved(client))
	{
		// From one dance to another he keeps facing the same way, wherever the camera is.
		angles = g_vView[client];
	}
	angles[0] = 0.0;
	angles[2] = 0.0;

	DispatchKeyValue(prop, "model", MODEL);
	DispatchKeyValue(prop, "solid", "0");
	DispatchKeyValue(prop, "rendermode", "10");
	if (g_sEmotes[emote][Emote_Intro][0])
	{
		// As a key value: the SetDefaultAnimation input keeps a pointer to a buffer that the next input overwrites.
		DispatchKeyValue(prop, "DefaultAnim", g_sEmotes[emote][Emote_Anim]);
	}
	DispatchKeyValueVector(prop, "origin", origin);
	DispatchKeyValueVector(prop, "angles", angles);
	if (!DispatchSpawn(prop))
	{
		RemoveEntity(prop);
		return -1;
	}
	ActivateEntity(prop);
	SetCameraHeight(prop);
	return prop;
}

bool IsTimeAllowed()
{
	return g_cvWhen.IntValue != 1 || g_bRoundOver || GameRules_GetProp("m_bFreezePeriod");
}

StartResult CanStart(int client, bool forced, bool allowHeld = false)
{
	if (!g_cvEnabled.BoolValue)
	{
		return Start_Disabled;
	}
	if (!g_bMapAllowed)
	{
		return Start_Map;
	}
	if (!IsPlayerAlive(client))
	{
		return Start_Dead;
	}
	if (!IsTimeAllowed())
	{
		return Start_When;
	}
	if (!forced && GetCooldown(client) > 0.0)
	{
		return Start_Cooldown;
	}

	int flags = GetEntityFlags(client);
	if (!allowHeld && (flags & (FL_FROZEN | FL_ATCONTROLS) || GetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue") == 0.0))
	{
		return Start_Frozen;
	}

	MoveType movetype = GetEntityMoveType(client);
	if (g_iEmote[client] != -1)
	{
		// A dancer is held by this plugin, and will walk again when his dance stops.
		if (movetype == MOVETYPE_NONE)
		{
			movetype = MOVETYPE_WALK;
		}
	}
	else if (movetype == MOVETYPE_NONE || GetEntPropEnt(client, Prop_Data, "m_hMoveParent") != -1)
	{
		if (!allowHeld)
		{
			return Start_Frozen;
		}
		movetype = MOVETYPE_WALK;
	}
	if (movetype != MOVETYPE_WALK || !(flags & FL_ONGROUND) || GetEntProp(client, Prop_Data, "m_nWaterLevel") > 2)
	{
		return Start_Air;
	}
	if (flags & FL_DUCKING || GetEntProp(client, Prop_Send, "m_bDucking") || GetEntProp(client, Prop_Send, "m_bDucked"))
	{
		return Start_Ducked;
	}
	if (GetEntProp(client, Prop_Send, "m_bIsDefusing"))
	{
		return Start_Bomb;
	}

	int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (weapon != -1 && HasEntProp(weapon, Prop_Send, "m_bStartedArming") && GetEntProp(weapon, Prop_Send, "m_bStartedArming"))
	{
		return Start_Bomb;
	}
	return Start_Ok;
}

float GetCooldown(int client)
{
	return g_fLastStart[client] > 0.0 ? g_fLastStart[client] + g_cvCooldown.FloatValue - GetGameTime() : 0.0;
}

void CancelWeaponAction(int client)
{
	ClearProp(client, "m_bResumeZoom");

	int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (weapon != -1)
	{
		SetEntProp(weapon, Prop_Data, "m_bInReload", 0);
		ClearProp(weapon, "m_reloadState");	// Shotguns
		ClearProp(weapon, "m_bPinPulled");	// Grenades: releasing the key would throw it
	}
}

void ClearProp(int entity, const char[] prop)
{
	if (HasEntProp(entity, Prop_Send, prop))
	{
		SetEntProp(entity, Prop_Send, prop, 0);
	}
}

void AttachPlayer(int client, int prop)
{
	g_iEffects[client] = GetEntProp(client, Prop_Send, "m_fEffects");
	SetEntityMoveType(client, MOVETYPE_NONE);
	TeleportEntity(client, NULL_VECTOR, NULL_VECTOR, view_as<float>({ 0.0, 0.0, 0.0 }));
	SetVariantString("!activator");
	AcceptEntityInput(client, "SetParent", prop, prop);
	SetEntProp(client, Prop_Send, "m_fEffects", g_iEffects[client] | EF_BONEMERGE | EF_BONEMERGE_FASTCULL);

	g_iHud[client] = GetEntProp(client, Prop_Send, "m_iHideHUD");
	HideWeaponAndHud(client);
	SDKHook(client, SDKHook_PostThinkPost, Hook_PostThinkPost);
	SDKHook(client, SDKHook_Spawn, Hook_Spawn);
	SDKHook(client, SDKHook_OnTakeDamageAlive, Hook_TakeDamageAlive);
	SDKHook(client, SDKHook_WeaponDropPost, Hook_WeaponDropPost);
}

void SaveCamera(int client)
{
	g_iCameraMode[client] = GetEntProp(client, Prop_Send, "m_iObserverMode");
	SaveCameraTarget(client, GetEntPropEnt(client, Prop_Send, "m_hObserverTarget"));
	g_iCameraDraw[client] = GetEntProp(client, Prop_Send, "m_bDrawViewmodel");
	g_iCameraFov[client] = IsWeaponZoomed(client) ? 0 : GetEntProp(client, Prop_Send, "m_iFOV");
}

// As a reference: another player can take the index of one who leaves.
void SaveCameraTarget(int client, int target)
{
	g_iCameraTarget[client] = target > 0 ? EntIndexToEntRef(target) : target;
}

// Any other field of view was set by a plugin.
bool IsWeaponZoomed(int client)
{
	int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (weapon == -1)
	{
		return false;
	}

	char classname[32];
	GetEntityClassname(weapon, classname, sizeof(classname));
	int fov = GetEntProp(client, Prop_Send, "m_iFOV");
	if (StrEqual(classname, "weapon_awp"))
	{
		return fov == 40 || fov == 10;
	}
	if (StrEqual(classname, "weapon_scout") || StrEqual(classname, "weapon_g3sg1") || StrEqual(classname, "weapon_sg550"))
	{
		return fov == 40 || fov == 15;
	}
	return fov == 55 && (StrEqual(classname, "weapon_aug") || StrEqual(classname, "weapon_sg552"));
}

/**
 * Another plugin can set its camera during the dance, for example a store that applies it again after a respawn. That
 * camera is kept for the end, and the dance goes on with its own.
 */
void HoldCamera(int client)
{
	// The field of view stays as the other plugin sets it, and the last one is kept for the end.
	int fov = GetEntProp(client, Prop_Send, "m_iFOV");
	if (fov != g_iLastFov[client])
	{
		g_iLastFov[client] = fov;
		g_iCameraFov[client] = fov;
	}

	int mode = GetEntProp(client, Prop_Send, "m_iObserverMode");
	int target = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
	int draw = GetEntProp(client, Prop_Send, "m_bDrawViewmodel");
	if (mode == OBS_MODE_DEATHCAM && target == -1 && !draw)
	{
		return;
	}

	if (draw)
	{
		g_iCameraDraw[client] = draw;
	}
	if (mode != OBS_MODE_DEATHCAM || target != -1)
	{
		// The mode of the dance with another target: a third person camera, which hides the viewmodel too.
		if (mode == OBS_MODE_DEATHCAM)
		{
			g_iCameraDraw[client] = draw;
		}
		g_iCameraMode[client] = mode;
		SaveCameraTarget(client, target);
	}
	SetDanceCamera(client);
}

void SetDanceCamera(int client)
{
	SetEntProp(client, Prop_Send, "m_bDrawViewmodel", 0);
	SetEntPropEnt(client, Prop_Send, "m_hObserverTarget", -1);
	SetEntProp(client, Prop_Send, "m_iObserverMode", OBS_MODE_DEATHCAM);
}

void RestoreCamera(int client)
{
	HoldCamera(client);

	int target = g_iCameraTarget[client];
	if (target != -1 && target != 0 && (target = EntRefToEntIndex(target)) == INVALID_ENT_REFERENCE)
	{
		// What that camera was looking at is gone: first person.
		target = -1;
		g_iCameraMode[client] = OBS_MODE_NONE;
		g_iCameraDraw[client] = 1;
	}
	SetEntPropEnt(client, Prop_Send, "m_hObserverTarget", target);
	SetEntProp(client, Prop_Send, "m_iObserverMode", g_iCameraMode[client]);
	SetEntProp(client, Prop_Send, "m_bDrawViewmodel", g_iCameraDraw[client]);
	SetEntProp(client, Prop_Send, "m_iFOV", g_iCameraFov[client]);
}

// The eye angles of a dancer have those of the prop added.
void GetView(int client, float angles[3])
{
	GetEntPropVector(client, Prop_Data, "v_angle", angles);
}

// During the dance the mouse turns the camera, and the game takes it as the view of the player.
void SaveView(int client)
{
	if (!g_bView[client])
	{
		GetView(client, g_vView[client]);
		g_bView[client] = true;
	}
}

void RestoreView(int client)
{
	if (g_bView[client] && g_cvRestoreView.BoolValue && IsPlayerAlive(client))
	{
		TeleportEntity(client, NULL_VECTOR, g_vView[client], NULL_VECTOR);
	}
	g_bView[client] = false;
}

void StartCamera(int client)
{
	SetEntProp(client, Prop_Send, "m_iFOV", 0);	// The default one
	g_iLastFov[client] = 0;
	SetDanceCamera(client);

	// The client only lets this camera follow the mouse with mp_forcecamera 0. Nobody else gets this value.
	if (!IsFakeClient(client))
	{
		g_cvForceCamera.ReplicateToClient(client, "0");
	}
}

/**
 * With EF_BONEMERGE_FASTCULL the client places the player in the center of the prop's box, and the camera turns around
 * that point plus the view height. Moving the box moves the camera without touching the player.
 */
void SetCameraHeight(int prop)
{
	float mins[3] = { -16.0, -16.0, -36.0 }, maxs[3] = { 16.0, 16.0, 36.0 };
	float center = g_cvCameraHeight.FloatValue - VIEW_HEIGHT;
	mins[2] += center;
	maxs[2] += center;
	SetEntPropVector(prop, Prop_Send, "m_vecMins", mins);
	SetEntPropVector(prop, Prop_Send, "m_vecMaxs", maxs);
	if (HasEntProp(prop, Prop_Send, "m_vecMinsPreScaled"))
	{
		SetEntPropVector(prop, Prop_Send, "m_vecMinsPreScaled", mins);
		SetEntPropVector(prop, Prop_Send, "m_vecMaxsPreScaled", maxs);
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// While dancing
// ---------------------------------------------------------------------------------------------------------------------

bool WasMoved(int client)
{
	float origin[3];
	GetClientAbsOrigin(client, origin);
	return GetVectorDistance(origin, g_vOrigin[client]) > MOVED_DISTANCE;
}

// Right after a map teleport, before anything at the wrong place can touch the player.
void Hook_TeleportTouchPost(int entity, int other)
{
	if (0 < other <= MaxClients && g_iEmote[other] != -1 && WasMoved(other))
	{
		StopDance(other);
	}
}

void Hook_PostThinkPost(int client)
{
	HideWeaponAndHud(client);
	HoldCamera(client);

	if (WasMoved(client))
	{
		StopDance(client);
		return;
	}

	// Slaps take health and push without going through the damage hook.
	float velocity[3];
	int health = GetClientHealth(client);
	GetEntPropVector(client, Prop_Data, "m_vecVelocity", velocity);
	if (health < g_iHealth[client] || GetVectorLength(velocity) > 1.0 || GetEntityMoveType(client) != MOVETYPE_NONE)
	{
		StopDance(client);
		return;
	}
	g_iHealth[client] = health;

	if (!CheckGroundEntity(client))
	{
		return;
	}
	if (IsTrapComing(client))
	{
		StopDance(client);
		return;
	}

	float now = GetGameTime();
	if (now >= g_fNextCheck[client])
	{
		g_fNextCheck[client] = now + CHECK_INTERVAL;
		if (!HasGround(client))
		{
			StopDance(client);
			return;
		}
		MoveWatchers(client);
	}
}

void HideWeaponAndHud(int client)
{
	SetEntProp(client, Prop_Send, "m_iAddonBits", 0);

	int hud = GetEntProp(client, Prop_Send, "m_iHideHUD");
	if ((hud & HIDEHUD_AIM) != HIDEHUD_AIM)
	{
		SetEntProp(client, Prop_Send, "m_iHideHUD", hud | HIDEHUD_AIM);
	}

	HideActiveWeapon(client);
}

void HideActiveWeapon(int client)
{
	int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (weapon == -1)
	{
		return;
	}

	int effects = GetEntProp(weapon, Prop_Send, "m_fEffects");
	if (effects & EF_NODRAW || g_iHiddenCount[client] >= MAX_WEAPONS)
	{
		return;
	}
	SetEntProp(weapon, Prop_Send, "m_fEffects", effects | EF_NODRAW);
	g_iHidden[client][g_iHiddenCount[client]++] = EntIndexToEntRef(weapon);
}

/**
 * Back in first person, the client no longer animates the weapons the player had during the dance until it receives them
 * whole again. Not sending them to him for a moment makes the server do that. Nothing changes in the weapons.
 */
void ResendWeapons(int client)
{
	if (!IsClientInGame(client) || IsFakeClient(client) || !IsPlayerAlive(client))
	{
		return;
	}

	g_fResend[client] = GetGameTime() + RESEND_DELAY;
	int size = GetEntPropArraySize(client, Prop_Send, "m_hMyWeapons");
	for (int i = 0; i < size; i++)
	{
		int weapon = GetEntPropEnt(client, Prop_Send, "m_hMyWeapons", i);
		if (weapon != -1)
		{
			SDKUnhook(weapon, SDKHook_SetTransmit, Hook_WeaponTransmit);
			SDKHook(weapon, SDKHook_SetTransmit, Hook_WeaponTransmit);
			CreateTimer(RESEND_DELAY + RESEND_TIME + 0.1, Timer_ResendDone, EntIndexToEntRef(weapon), TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
		}
	}
}

bool IsResending(int client)
{
	return g_iEmote[client] == -1 && g_fResend[client] > 0.0 && GetGameTime() < g_fResend[client] + RESEND_TIME;
}

// Unloading the plugin stops the dances, but by then it can no longer send the weapons again: the next load does it. The
// same goes for whoever has just stopped dancing and is still waiting for his.
void SaveUnloaded()
{
	char list[MAXPLAYERS * 8];
	for (int i = 1; i <= MaxClients; i++)
	{
		if (g_iEmote[i] != -1 || IsClientInGame(i) && IsResending(i))
		{
			Format(list, sizeof(list), "%s%d ", list, GetClientUserId(i));
		}
	}
	g_cvResend.SetString(list);
}

void ResendUnloaded()
{
	char list[MAXPLAYERS * 8], users[MAXPLAYERS][8];
	g_cvResend.GetString(list, sizeof(list));
	g_cvResend.SetString("");
	int count = ExplodeString(list, " ", users, sizeof(users), sizeof(users[]));
	for (int i = 0; i < count; i++)
	{
		int client = GetClientOfUserId(StringToInt(users[i]));
		if (client)
		{
			ResendWeapons(client);
		}
	}
}

Action Hook_WeaponTransmit(int weapon, int client)
{
	if (IsResending(client) && GetGameTime() >= g_fResend[client] && GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity") == client)
	{
		return Plugin_Handled;
	}
	return Plugin_Continue;
}

Action Timer_ResendDone(Handle timer, int ref)
{
	int weapon = EntRefToEntIndex(ref);
	if (weapon == INVALID_ENT_REFERENCE)
	{
		return Plugin_Stop;
	}

	// Another dance ended meanwhile.
	int owner = GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity");
	if (0 < owner <= MaxClients && IsResending(owner))
	{
		return Plugin_Continue;
	}
	SDKUnhook(weapon, SDKHook_SetTransmit, Hook_WeaponTransmit);
	return Plugin_Stop;
}

void ShowWeapon(int weapon)
{
	SetEntProp(weapon, Prop_Send, "m_fEffects", GetEntProp(weapon, Prop_Send, "m_fEffects") & ~EF_NODRAW);
}

// Distance the entity under the player moved since the dance started. Returns false if it is gone.
bool GetGroundMovement(int client, float move[3])
{
	int ground = EntRefToEntIndex(g_iGroundRef[client]);
	if (ground == INVALID_ENT_REFERENCE)
	{
		return false;
	}

	float origin[3];
	GetEntPropVector(ground, Prop_Data, "m_vecAbsOrigin", origin);
	SubtractVectors(origin, g_vGround[client], move);
	return true;
}

// Stops the dance if the entity under the player moved, turned or is gone.
bool CheckGroundEntity(int client)
{
	int ground = g_iGround[client];
	if (ground <= 0)
	{
		return true;
	}

	float move[3];
	if (GetGroundMovement(client, move))
	{
		// Players turn to face where they look, which does not move whoever stands on them.
		bool turned;
		if (ground > MaxClients)
		{
			float angles[3];
			GetEntPropVector(ground, Prop_Data, "m_angAbsRotation", angles);
			turned = GetVectorDistance(angles, g_vGroundAngles[client]) > 0.1;
		}
		if (GetVectorLength(move) < 0.1 && !turned)
		{
			return true;
		}
	}

	StopDance(client);
	return false;
}

/**
 * The game ignores players without movement when it pushes or crushes, so doors, moving walls and push triggers would go
 * through a dancer. He is released right before they reach him, and then they work as with anyone else.
 */
bool IsTrapComing(int client)
{
	float mins[3], maxs[3];
	GetClientMins(client, mins);
	GetClientMaxs(client, maxs);
	for (int i = 0; i < 3; i++)
	{
		mins[i] += g_vOrigin[client][i] - TRAP_RANGE;
		maxs[i] += g_vOrigin[client][i] + TRAP_RANGE;
	}
	g_bTrap = false;
	TR_EnumerateEntitiesBox(mins, maxs, PARTITION_NON_STATIC_EDICTS, Enumerate_Traps, client);
	return g_bTrap;
}

bool Enumerate_Traps(int entity, int client)
{
	if (entity <= MaxClients || entity == g_iGround[client] || !IsValidEntity(entity))
	{
		return true;
	}

	float move[3], margin;
	if (GetEntityMoveType(entity) == MOVETYPE_PUSH)
	{
		if (GetEntProp(entity, Prop_Send, "m_usSolidFlags") & FSOLID_NOT_SOLID || !GetMovement(entity, move, margin))
		{
			return true;
		}
	}
	else
	{
		char classname[16];
		GetEntityClassname(entity, classname, sizeof(classname));
		if (!StrEqual(classname, "trigger_push") || GetEntProp(entity, Prop_Data, "m_bDisabled"))
		{
			return true;
		}
	}

	// Moving the player backwards against the still entity is the same as moving the entity against him.
	float start[3], end[3], mins[3], maxs[3];
	start = g_vOrigin[client];
	SubtractVectors(start, move, end);
	GetClientMins(client, mins);
	GetClientMaxs(client, maxs);
	mins[0] -= margin;
	mins[1] -= margin;
	maxs[0] += margin;
	maxs[1] += margin;
	Handle trace = TR_ClipRayHullToEntityEx(start, end, mins, maxs, MASK_PLAYERSOLID, entity);
	g_bTrap = TR_DidHit(trace);
	delete trace;
	return !g_bTrap;
}

// Distance an entity travels in the next ticks, with whatever carries it. False when it is still.
bool GetMovement(int entity, float move[3], float &margin)
{
	bool moving;
	float time = GetTickInterval() * TRAP_TICKS;
	for (int part = entity; part > 0; part = GetEntPropEnt(part, Prop_Data, "m_hMoveParent"))
	{
		float velocity[3], spin[3];
		GetEntPropVector(part, Prop_Data, "m_vecVelocity", velocity);
		GetEntPropVector(part, Prop_Data, "m_vecAngVelocity", spin);
		if (GetVectorLength(velocity) > 0.1)
		{
			moving = true;
			ScaleVector(velocity, time);
			AddVectors(move, velocity, move);
		}
		if (GetVectorLength(spin) > 0.1)
		{
			// Something that spins can arrive from any side.
			moving = true;
			margin = 8.0;
		}
	}
	return moving;
}

bool HasGround(int client)
{
	float start[3], end[3], mins[3], maxs[3];
	start = g_vOrigin[client];
	end = g_vOrigin[client];
	start[2] += 1.0;
	end[2] -= 4.0;
	GetClientMins(client, mins);
	GetClientMaxs(client, maxs);
	Handle trace = TR_TraceHullFilterEx(start, end, mins, maxs, MASK_PLAYERSOLID, Filter_Ground, client);
	bool hit = TR_DidHit(trace);
	delete trace;
	return hit;
}

// Players only count as ground when the dance started on top of them.
bool Filter_Ground(int entity, int mask, int client)
{
	return entity == 0 || entity > MaxClients || entity == g_iGround[client];
}

// First person spectators would see from inside the dancer's body.
void MoveWatchers(int client)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (i == client || !IsClientInGame(i) || IsFakeClient(i))
		{
			continue;
		}

		int mode = GetEntProp(i, Prop_Send, "m_iObserverMode");
		int target = GetEntPropEnt(i, Prop_Send, "m_hObserverTarget");
		if (target == client)
		{
			if (mode == OBS_MODE_IN_EYE)
			{
				SetEntProp(i, Prop_Send, "m_iObserverMode", OBS_MODE_CHASE);
				g_iWatching[i] = client;
			}
		}
		else if (g_iWatching[i] == client)
		{
			// Now watching someone else: another dancer keeps the camera, anyone else goes back to first person.
			bool dancer = 0 < target <= MaxClients && g_iEmote[target] != -1;
			g_iWatching[i] = dancer && mode == OBS_MODE_CHASE ? target : 0;
			if (!dancer && mode == OBS_MODE_CHASE)
			{
				SetEntProp(i, Prop_Send, "m_iObserverMode", OBS_MODE_IN_EYE);
			}
		}
	}
}

void RestoreWatchers(int client)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (g_iWatching[i] != client)
		{
			continue;
		}
		g_iWatching[i] = 0;
		if (IsClientInGame(i) && GetEntProp(i, Prop_Send, "m_iObserverMode") == OBS_MODE_CHASE)
		{
			SetEntProp(i, Prop_Send, "m_iObserverMode", OBS_MODE_IN_EYE);
		}
	}
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
	g_iButtons[client] = buttons;
	if (!g_bLoaded[client])
	{
		g_bLoaded[client] = true;
		if (IsFakeClient(client) || AreClientCookiesCached(client))
		{
			SetReady(client);
		}
		else
		{
			CreateTimer(COOKIES_WAIT, Timer_NoCookies, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
		}
	}
	if (!g_iDancers || g_iEmote[client] == -1)
	{
		return Plugin_Continue;
	}

	// Before this command runs: the game saves the position in it and brings back to it a player who lands on another one.
	if (WasMoved(client))
	{
		StopDance(client);
		return Plugin_Continue;
	}

	// A key that was already down when the dance started does not count until it is released.
	g_iHeld[client] &= buttons;
	if (buttons & STOP_BUTTONS & ~g_iHeld[client])
	{
		StopDance(client);
		if (g_cvRestoreView.BoolValue)
		{
			// This command still has the angles of the camera.
			GetClientEyeAngles(client, angles);
		}
	}
	buttons &= ~STOP_BUTTONS;
	weapon = 0;
	return Plugin_Changed;
}

void Output_AnimationDone(const char[] output, int caller, int activator, float delay)
{
	int ref = EntIndexToEntRef(caller);
	for (int i = 1; i <= MaxClients; i++)
	{
		if (g_iEmote[i] != -1 && g_iProp[i] == ref)
		{
			if (--g_iAnimsLeft[i] <= 0)
			{
				StopDance(i);
			}
			return;
		}
	}
}

// The game sets the spawn point as a local position: a player still attached to the prop would end far from it.
Action Hook_Spawn(int client)
{
	StopDance(client);
	return Plugin_Continue;
}

// Before the damage is applied, so death and ragdoll happen with the player already released.
Action Hook_TakeDamageAlive(int victim, int &attacker, int &inflictor, float &damage, int &damagetype)
{
	if (damage > 0.0)
	{
		StopDance(victim);
	}
	return Plugin_Continue;
}

void Hook_WeaponDropPost(int client, int weapon)
{
	if (weapon <= 0 || !IsValidEntity(weapon))
	{
		return;
	}

	int ref = EntIndexToEntRef(weapon);
	for (int i = 0; i < g_iHiddenCount[client]; i++)
	{
		if (g_iHidden[client][i] == ref)
		{
			ShowWeapon(weapon);
			return;
		}
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// Stopping a dance
// ---------------------------------------------------------------------------------------------------------------------

void StopAll()
{
	for (int i = 1; i <= MaxClients; i++)
	{
		StopDance(i);
	}
}

// Only way to end a dance.
void StopDance(int client)
{
	if (g_iEmote[client] == -1)
	{
		return;
	}

	// The game deletes the children of a deleted entity, and the player is one: release him first.
	int prop = EntRefToEntIndex(g_iProp[client]);
	ReleasePlayer(client);
	if (prop != INVALID_ENT_REFERENCE)
	{
		RemoveEntity(prop);
	}
}

void ReleasePlayer(int client)
{
	g_iEmote[client] = -1;
	g_iProp[client] = INVALID_ENT_REFERENCE;
	g_iDancers--;

	int active = -1;
	if (IsClientInGame(client) && IsValidEntity(client))
	{
		SDKUnhook(client, SDKHook_PostThinkPost, Hook_PostThinkPost);
		SDKUnhook(client, SDKHook_Spawn, Hook_Spawn);
		SDKUnhook(client, SDKHook_OnTakeDamageAlive, Hook_TakeDamageAlive);
		SDKUnhook(client, SDKHook_WeaponDropPost, Hook_WeaponDropPost);

		active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
		StopMusic(client);

		// Teleported by the map or by another plugin. The game takes the destination as relative to the prop, but not the
		// speed. If he is still in the center of the prop, it was the prop that was moved, and he goes with it.
		bool moved = IsPlayerAlive(client) && WasMoved(client);
		float destination[3], push[3];
		if (moved)
		{
			GetEntPropVector(client, Prop_Data, "m_vecOrigin", destination);
			if (GetVectorLength(destination) <= MOVED_DISTANCE)
			{
				GetClientAbsOrigin(client, destination);
			}
			GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", push);
		}
		AcceptEntityInput(client, "ClearParent");
		if (moved)
		{
			TeleportEntity(client, destination, NULL_VECTOR, push);
		}
		else if (IsPlayerAlive(client) && g_iGround[client] > MaxClients && GetGroundMovement(client, push)
			&& GetVectorLength(push) > 0.0 && GetVectorLength(push) < 64.0)
		{
			// A player without movement is not carried by platforms: he would end inside a rising one.
			AddVectors(g_vOrigin[client], push, destination);
			TeleportEntity(client, destination, NULL_VECTOR, NULL_VECTOR);
		}
		RestoreBits(client, "m_fEffects", EF_BONEMERGE | EF_BONEMERGE_FASTCULL, g_iEffects[client]);
		RestoreBits(client, "m_iHideHUD", HIDEHUD_AIM, g_iHud[client]);
		if (IsPlayerAlive(client))
		{
			// Noclip or another movement given meanwhile stays.
			if (GetEntityMoveType(client) == MOVETYPE_NONE && !g_bKeepHeld[client])
			{
				SetEntityMoveType(client, MOVETYPE_WALK);
			}
			RestoreCamera(client);

			// Whoever teleports him also decides where he looks.
			if (moved)
			{
				g_bView[client] = false;
			}
			else if (!g_bChanging[client])
			{
				RestoreView(client);
			}
		}
		else
		{
			g_bView[client] = false;
			SetEntProp(client, Prop_Send, "m_bDrawViewmodel", 1);
		}
		if (!IsFakeClient(client))
		{
			char value[8];
			g_cvForceCamera.GetString(value, sizeof(value));
			g_cvForceCamera.ReplicateToClient(client, value);
		}
		RestoreWatchers(client);
	}

	for (int i = 0; i < g_iHiddenCount[client]; i++)
	{
		int weapon = EntRefToEntIndex(g_iHidden[client][i]);
		// A holstered weapon is hidden by the game too, and shown again when it is drawn.
		if (weapon != INVALID_ENT_REFERENCE && (weapon == active || GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity") == -1))
		{
			ShowWeapon(weapon);
		}
	}
	g_iHiddenCount[client] = 0;

	ResendWeapons(client);

	Call_StartForward(g_fwdEnd);
	Call_PushCell(client);
	Call_Finish();
}

// Gives back only the bits changed by the dance, so changes made meanwhile by the game or other plugins stay.
void RestoreBits(int client, const char[] prop, int bits, int old)
{
	SetEntProp(client, Prop_Send, prop, (GetEntProp(client, Prop_Send, prop) & ~bits) | (old & bits));
}

public void OnEntityCreated(int entity, const char[] classname)
{
	if (StrEqual(classname, "trigger_teleport"))
	{
		SDKHook(entity, SDKHook_TouchPost, Hook_TeleportTouchPost);
	}
}

// Called before the game deletes the children, so a dancer survives a round restart or any other deletion of the prop.
public void OnEntityDestroyed(int entity)
{
	if (!g_iDancers || entity <= MaxClients)
	{
		return;
	}

	int ref = EntIndexToEntRef(entity);
	for (int i = 1; i <= MaxClients; i++)
	{
		if (g_iEmote[i] != -1 && g_iProp[i] == ref)
		{
			ReleasePlayer(i);
			return;
		}
	}
}

void Event_StopPlayer(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client)
	{
		StopDance(client);
	}
}

void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	g_bRoundOver = false;
	StopAll();
}

void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
	g_bRoundOver = true;
}

void Event_FreezeEnd(Event event, const char[] name, bool dontBroadcast)
{
	if (g_cvWhen.IntValue == 1)
	{
		StopAll();
	}
}

/**
 * Fun Commands holds players in the same way as a dance, so ending the dance would free whoever was frozen during it.
 * The dance stops here, and the player stays held until Fun Commands releases him.
 */
public Action OnLogAction(Handle source, Identity ident, int client, int target, const char[] message)
{
	if (ident != Identity_Plugin || target < 1 || target > MaxClients || g_iEmote[target] == -1
		|| StrContains(message, "\" froze \"") == -1 || GetEntityMoveType(target) != MOVETYPE_NONE)
	{
		return Plugin_Continue;
	}

	// Any plugin can log the same words, but only this one releases the player later.
	char file[PLATFORM_MAX_PATH];
	GetPluginFilename(source, file, sizeof(file));
	int name = FindCharInString(file, '/', true);
	if (name == -1)
	{
		name = FindCharInString(file, '\\', true);
	}
	if (StrEqual(file[name + 1], "funcommands.smx", false))
	{
		g_bKeepHeld[target] = true;
		StopDance(target);
		g_bKeepHeld[target] = false;
	}
	return Plugin_Continue;
}

Action Listener_Stop(int client, const char[] command, int argc)
{
	if (client)
	{
		StopDance(client);
	}
	return Plugin_Continue;
}

Action Listener_Block(int client, const char[] command, int argc)
{
	return client && g_iEmote[client] != -1 ? Plugin_Handled : Plugin_Continue;
}

// ---------------------------------------------------------------------------------------------------------------------
// Music
// ---------------------------------------------------------------------------------------------------------------------

void StartMusic(int client, int emote)
{
	g_sSound[client][0] = '\0';
	bool alternative = emote == EMOTE_DANCE_MOVES && g_bSoundAlternative && (!g_bSound[emote] || GetRandomInt(0, 1));
	if (!g_cvSounds.BoolValue || !(alternative || g_bSound[emote]))
	{
		return;
	}

	GetSoundPath(alternative ? SOUND_DANCE_MOVES_2 : g_sEmotes[emote][Emote_Sound], g_sSound[client], sizeof(g_sSound[]));

	int clients[MAXPLAYERS], count;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && !IsFakeClient(i) && g_bHears[i])
		{
			clients[count++] = i;
		}
	}
	if (count)
	{
		EmitSound(clients, count, g_sSound[client], client, SOUND_CHANNEL, g_cvSoundLevel.IntValue, SND_NOFLAGS, g_cvVolume.FloatValue);
	}
}

void StopMusic(int client)
{
	if (g_sSound[client][0])
	{
		StopSound(client, SOUND_CHANNEL, g_sSound[client]);
		g_sSound[client][0] = '\0';
	}
}

void SetMuted(int client, bool muted)
{
	g_bMuted[client] = muted;
	g_hMuteCookie.Set(client, muted ? "1" : "0");
	if (!g_bAnswered[client])
	{
		g_bChosen[client] = true;
	}
	if (!g_bReady[client])
	{
		g_bReady[client] = g_bLoaded[client];
	}
	UpdateListener(client);
}

// Starts or stops, for one player, the music of the dances already going on. Dances that end by themselves are not started again.
void SendMusic(int client, bool start)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (g_iEmote[i] == -1 || !g_sSound[i][0])
		{
			continue;
		}
		if (!start)
		{
			EmitSoundToClient(client, g_sSound[i], i, SOUND_CHANNEL, g_cvSoundLevel.IntValue, SND_STOP);
		}
		else if (g_sEmotes[g_iEmote[i]][Emote_Loop][0])
		{
			EmitSoundToClient(client, g_sSound[i], i, SOUND_CHANNEL, g_cvSoundLevel.IntValue, SND_NOFLAGS, g_cvVolume.FloatValue);
		}
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// Player commands and menus
// ---------------------------------------------------------------------------------------------------------------------

Action Command_Emotes(int client, int args)
{
	if (!client)
	{
		ReplyToCommand(client, "[SM] %t", "Command is in-game only");
		return Plugin_Handled;
	}

	if (!g_cvEnabled.BoolValue || !g_bMapAllowed)
	{
		CPrintToChat(client, "%t %t", "Prefix", g_sReasons[g_cvEnabled.BoolValue ? Start_Map : Start_Disabled]);
		return Plugin_Handled;
	}
	if (!CanUse(client, true) && !CanUse(client, false))
	{
		CPrintToChat(client, "%t %t", "Prefix", "No access");
		if (!args)
		{
			// He can still mute the music of the others.
			ShowMainMenu(client);
		}
		return Plugin_Handled;
	}
	if (!args)
	{
		ShowMainMenu(client);
		return Plugin_Handled;
	}

	char search[64];
	GetCmdArgString(search, sizeof(search));
	StripQuotes(search);
	TrimString(search);

	int found[EMOTE_COUNT];
	int count = FindEmotes(client, search, found, true);
	if (!count)
	{
		CPrintToChat(client, "%t %t", "Prefix", "No match");
	}
	else if (count == 1)
	{
		PlayerStart(client, found[0]);
	}
	else
	{
		Menu menu = new Menu(MenuHandler_Search);
		menu.SetTitle("%T\n ", "Several matches", client);
		for (int i = 0; i < count; i++)
		{
			AddEmoteItem(menu, client, found[i]);
		}
		menu.Display(client, MENU_TIME_FOREVER);
	}
	return Plugin_Handled;
}

bool CanUse(int client, bool gesture)
{
	int needed = g_iAccess[view_as<int>(gesture)];
	if (!needed)
	{
		return true;
	}
	int bits = GetUserFlagBits(client);
	return (bits & ADMFLAG_ROOT) != 0 || (bits & needed) == needed;
}

bool IsGesture(int emote)
{
	return emote < GESTURE_COUNT || (emote >= EMOTE_LAST_GESTURES && emote < EMOTE_LAST_DANCES);
}

int GetRandomEmote(bool gesture)
{
	int lastGestures = EMOTE_LAST_DANCES - EMOTE_LAST_GESTURES;
	if (!gesture)
	{
		int dance = GetRandomInt(GESTURE_COUNT, EMOTE_COUNT - lastGestures - 1);
		return dance < EMOTE_LAST_GESTURES ? dance : dance + lastGestures;
	}
	int emote = GetRandomInt(0, GESTURE_COUNT + lastGestures - 1);
	return emote < GESTURE_COUNT ? emote : emote - GESTURE_COUNT + EMOTE_LAST_GESTURES;
}

/**
 * Finds dances by full or partial name, in English and in the client's language. An exact name wins over partial ones.
 */
int FindEmotes(int client, const char[] search, int found[EMOTE_COUNT], bool checkAccess)
{
	int count, exact = -1;
	if (!search[0])
	{
		return 0;
	}

	bool gestures = !checkAccess || CanUse(client, true);
	bool dances = !checkAccess || CanUse(client, false);

	char name[64];
	for (int i = 0; i < EMOTE_COUNT && exact == -1; i++)
	{
		if (IsGesture(i) ? !gestures : !dances)
		{
			continue;
		}
		// The phrase key is the English name.
		FormatEx(name, sizeof(name), "%T", g_sEmotes[i][Emote_Name], client);
		if (StrEqual(g_sEmotes[i][Emote_Name], search, false) || StrEqual(name, search, false))
		{
			exact = i;
		}
		else if (StrContains(g_sEmotes[i][Emote_Name], search, false) != -1 || StrContains(name, search, false) != -1)
		{
			found[count++] = i;
		}
	}
	if (exact != -1)
	{
		found[0] = exact;
		return 1;
	}
	return count;
}

// False when the player is gone: the forwards of other plugins can kick him.
bool PlayerStart(int client, int emote)
{
	StartResult result = StartDance(client, emote);
	if (!IsClientInGame(client))
	{
		return false;
	}
	if (result == Start_Cooldown)
	{
		CPrintToChat(client, "%t %t", "Prefix", "Cooldown", RoundToCeil(GetCooldown(client)));
	}
	else if (result != Start_Ok)
	{
		CPrintToChat(client, "%t %t", "Prefix", g_sReasons[result]);
	}
	return true;
}

void AddEmoteItem(Menu menu, int client, int emote)
{
	char info[8], name[64];
	IntToString(emote, info, sizeof(info));
	FormatEx(name, sizeof(name), "%T", g_sEmotes[emote][Emote_Name], client);
	menu.AddItem(info, name);
}

int GetMenuEmote(Menu menu, int item)
{
	char info[8];
	menu.GetItem(item, info, sizeof(info));
	return StringToInt(info);
}

void AddPhraseItem(Menu menu, int client, const char[] phrase)
{
	char text[64];
	FormatEx(text, sizeof(text), "%T", phrase, client);
	menu.AddItem(phrase, text);
}

void ShowMainMenu(int client)
{
	Menu menu = new Menu(MenuHandler_Main);
	menu.SetTitle("%T\n ", "Menu title", client);
	bool gestures = CanUse(client, true), dances = CanUse(client, false);
	if (gestures)
	{
		AddPhraseItem(menu, client, "Random gesture");
	}
	if (dances)
	{
		AddPhraseItem(menu, client, "Random dance");
	}
	if (gestures)
	{
		AddPhraseItem(menu, client, "Gestures");
	}
	if (dances)
	{
		AddPhraseItem(menu, client, "Dances");
	}
	AddPhraseItem(menu, client, g_bMuted[client] ? "Unmute music" : "Mute music");
	menu.Display(client, MENU_TIME_FOREVER);
}

int MenuHandler_Main(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_End)
	{
		delete menu;
	}
	else if (action == MenuAction_Select)
	{
		char info[32];
		menu.GetItem(item, info, sizeof(info));
		if (StrEqual(info, "Gestures") || StrEqual(info, "Dances"))
		{
			ShowListMenu(client, info[0] == 'G', 0);
			return 0;
		}
		if (StrEqual(info, "Random gesture") || StrEqual(info, "Random dance"))
		{
			bool gesture = info[7] == 'g';
			if (CanUse(client, gesture) && !PlayerStart(client, GetRandomEmote(gesture)))
			{
				return 0;
			}
		}
		else
		{
			SetMuted(client, StrEqual(info, "Mute music"));
			CPrintToChat(client, "%t %t", "Prefix", g_bMuted[client] ? "Music muted" : "Music unmuted");
		}
		ShowMainMenu(client);
	}
	return 0;
}

void ShowListMenu(int client, bool gestures, int first)
{
	if (!CanUse(client, gestures))
	{
		return;
	}

	Menu menu = new Menu(gestures ? MenuHandler_Gestures : MenuHandler_Dances);
	menu.SetTitle("%T\n ", gestures ? "Gestures" : "Dances", client);
	for (int i = 0; i < EMOTE_COUNT; i++)
	{
		if (IsGesture(i) == gestures)
		{
			AddEmoteItem(menu, client, i);
		}
	}
	menu.ExitBackButton = true;
	menu.DisplayAt(client, first, MENU_TIME_FOREVER);
}

int MenuHandler_Gestures(Menu menu, MenuAction action, int client, int item)
{
	return HandleList(menu, action, client, item, true);
}

int MenuHandler_Dances(Menu menu, MenuAction action, int client, int item)
{
	return HandleList(menu, action, client, item, false);
}

int HandleList(Menu menu, MenuAction action, int client, int item, bool gestures)
{
	if (action == MenuAction_End)
	{
		delete menu;
	}
	else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack)
	{
		ShowMainMenu(client);
	}
	else if (action == MenuAction_Select)
	{
		if (CanUse(client, gestures) && !PlayerStart(client, GetMenuEmote(menu, item)))
		{
			return 0;
		}
		ShowListMenu(client, gestures, menu.Selection);
	}
	return 0;
}

int MenuHandler_Search(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_End)
	{
		delete menu;
	}
	else if (action == MenuAction_Select)
	{
		int emote = GetMenuEmote(menu, item);
		if (CanUse(client, IsGesture(emote)))
		{
			PlayerStart(client, emote);
		}
	}
	return 0;
}

// ---------------------------------------------------------------------------------------------------------------------
// Admins
// ---------------------------------------------------------------------------------------------------------------------

Action Command_SetEmote(int client, int args)
{
	if (args < 1)
	{
		ReplyToCommand(client, "[SM] %t", "Set usage");
		return Plugin_Handled;
	}

	char pattern[MAX_TARGET_LENGTH], search[64];
	GetCmdArg(1, pattern, sizeof(pattern));
	for (int i = 2; i <= args; i++)
	{
		char part[64];
		GetCmdArg(i, part, sizeof(part));
		Format(search, sizeof(search), "%s%s%s", search, i > 2 ? " " : "", part);
	}

	int emote = -1;
	if (search[0])
	{
		int number;
		if (StringToIntEx(search, number) == strlen(search))
		{
			emote = number - 1;
			if (emote < 0 || emote >= EMOTE_COUNT)
			{
				ReplyToCommand(client, "[SM] %t", "Invalid number", EMOTE_COUNT);
				return Plugin_Handled;
			}
		}
		else
		{
			int found[EMOTE_COUNT];
			int count = FindEmotes(client, search, found, false);
			if (count != 1)
			{
				ReplyToCommand(client, "[SM] %t", count ? "Several matches" : "No match");
				return Plugin_Handled;
			}
			emote = found[0];
		}
	}

	char targetName[MAX_TARGET_LENGTH];
	int targets[MAXPLAYERS];
	bool isPhrase;
	int count = ProcessTargetString(pattern, client, targets, sizeof(targets), COMMAND_FILTER_ALIVE, targetName, sizeof(targetName), isPhrase);
	if (count <= 0)
	{
		ReplyToTargetError(client, count);
		return Plugin_Handled;
	}

	int started;
	for (int i = 0; i < count; i++)
	{
		if (AdminStart(client, targets[i], emote))
		{
			started++;
		}
	}
	if (started && (!client || IsClientInGame(client)))
	{
		if (isPhrase)
		{
			ShowActivity2(client, "[SM] ", "%t", "Set emote", targetName);
		}
		else
		{
			ShowActivity2(client, "[SM] ", "%t", "Set emote", "_s", targetName);
		}
	}
	return Plugin_Handled;
}

// Random dance when emote is -1. Tells the admin why when it cannot start.
bool AdminStart(int client, int target, int emote)
{
	if (emote == -1)
	{
		emote = GetRandomInt(0, EMOTE_COUNT - 1);
	}

	// The forwards of other plugins can kick the admin or any target.
	if (!IsClientInGame(target) || client && !IsClientInGame(client))
	{
		return false;
	}
	StartResult result = StartDance(target, emote, true);
	if (!IsClientInGame(target) || client && !IsClientInGame(client))
	{
		return false;
	}
	if (result != Start_Ok)
	{
		ReplyToCommand(client, "[SM] %N: %t", target, g_sReasons[result]);
		return false;
	}
	LogAction(client, target, "\"%L\" made \"%L\" dance (%s)", client, target, g_sEmotes[emote][Emote_Name]);
	return true;
}

public void OnLibraryRemoved(const char[] name)
{
	if (StrEqual(name, "adminmenu"))
	{
		g_hTopMenu = null;
	}
}

public void OnAdminMenuReady(Handle topmenu)
{
	TopMenu menu = TopMenu.FromHandle(topmenu);
	if (menu == g_hTopMenu)
	{
		return;
	}

	g_hTopMenu = menu;
	TopMenuObject category = menu.FindCategory(ADMINMENU_PLAYERCOMMANDS);
	if (category != INVALID_TOPMENUOBJECT)
	{
		menu.AddItem("sm_setemote", TopMenu_SetEmote, category, "sm_setemote", ADMFLAG_GENERIC);
	}
}

void TopMenu_SetEmote(TopMenu topmenu, TopMenuAction action, TopMenuObject item, int client, char[] buffer, int maxlength)
{
	if (action == TopMenuAction_DisplayOption)
	{
		FormatEx(buffer, maxlength, "%T", "Make dance", client);
	}
	else if (action == TopMenuAction_SelectOption)
	{
		ShowTargetMenu(client);
	}
}

void ShowTargetMenu(int client)
{
	Menu menu = new Menu(MenuHandler_Target);
	menu.SetTitle("%T\n ", "Make dance", client);
	menu.ExitBackButton = true;
	AddTargetsToMenu2(menu, client, COMMAND_FILTER_ALIVE);
	menu.Display(client, MENU_TIME_FOREVER);
}

int MenuHandler_Target(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_End)
	{
		delete menu;
	}
	else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack && g_hTopMenu)
	{
		g_hTopMenu.Display(client, TopMenuPosition_LastCategory);
	}
	else if (action == MenuAction_Select)
	{
		char info[16];
		menu.GetItem(item, info, sizeof(info));
		g_iAdminTarget[client] = StringToInt(info);
		ShowAdminListMenu(client, 0);
	}
	return 0;
}

void ShowAdminListMenu(int client, int first)
{
	Menu menu = new Menu(MenuHandler_AdminList);
	menu.SetTitle("%T\n ", "Make dance", client);
	menu.ExitBackButton = true;
	for (int i = 0; i < EMOTE_COUNT; i++)
	{
		AddEmoteItem(menu, client, i);
	}
	menu.DisplayAt(client, first, MENU_TIME_FOREVER);
}

int MenuHandler_AdminList(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_End)
	{
		delete menu;
	}
	else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack)
	{
		ShowTargetMenu(client);
	}
	else if (action == MenuAction_Select)
	{
		if (!CheckCommandAccess(client, "sm_setemote", ADMFLAG_GENERIC))
		{
			return 0;
		}

		int target = GetClientOfUserId(g_iAdminTarget[client]);
		if (!target || !IsClientInGame(target))
		{
			PrintToChat(client, "[SM] %t", "Player no longer available");
			ShowTargetMenu(client);
		}
		else if (!CanUserTarget(client, target))
		{
			PrintToChat(client, "[SM] %t", "Unable to target");
			ShowTargetMenu(client);
		}
		else
		{
			ReplySource source = SetCmdReplySource(SM_REPLY_TO_CHAT);
			bool started = AdminStart(client, target, GetMenuEmote(menu, item));
			SetCmdReplySource(source);
			if (!IsClientInGame(client))
			{
				return 0;
			}
			if (started)
			{
				char name[MAX_NAME_LENGTH];
				GetClientName(target, name, sizeof(name));
				ShowActivity2(client, "[SM] ", "%t", "Set emote", "_s", name);
			}
			ShowAdminListMenu(client, menu.Selection);
		}
	}
	return 0;
}

// ---------------------------------------------------------------------------------------------------------------------
// API
// ---------------------------------------------------------------------------------------------------------------------

any Native_IsClientEmoting(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if (client < 1 || client > MaxClients)
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Invalid client index %d", client);
	}
	return g_iEmote[client] != -1;
}
