/* sr4_steam_imports.h - GENERATED from steam_needed_pfns.txt (do not hand-edit).
 * X(field, "export name", PFN type) for the 15 flat + 61 class-wrapper symbols
 * from steam_needed_pfns.txt plus the 1 extra wrapper DeleteLobbyData (77).
 * Flat helper typedefs missing from steam_abi.h are declared below. */
#ifndef SR4_STEAM_IMPORTS_H
#define SR4_STEAM_IMPORTS_H

#pragma warning(push)
#pragma warning(disable: 4201 4115) /* nameless struct/union + callback typedef in steam_abi.h */
#include "steam_abi.h"
#pragma warning(pop)

typedef void (*PFN_SteamAPI_SteamNetworkingMessage_t_Release)(SteamNetworkingMessage_t *pMsg);
typedef void (*PFN_SteamAPI_SteamNetworkingIdentity_SetSteamID64)(SteamNetworkingIdentity *self, uint64 steamID64);
typedef void (*PFN_SteamAPI_SteamNetworkingIdentity_Clear)(SteamNetworkingIdentity *self);

#define SR4_STEAM_FN_LIST(X) \
    X(GetHSteamPipe, "SteamAPI_GetHSteamPipe", PFN_SteamAPI_GetHSteamPipe) \
    X(GetHSteamUser, "SteamAPI_GetHSteamUser", PFN_SteamAPI_GetHSteamUser) \
    X(RegisterCallback, "SteamAPI_RegisterCallback", PFN_SteamAPI_RegisterCallback) \
    X(UnregisterCallback, "SteamAPI_UnregisterCallback", PFN_SteamAPI_UnregisterCallback) \
    X(IsSteamRunning, "SteamAPI_IsSteamRunning", PFN_SteamAPI_IsSteamRunning) \
    X(SteamMatchmaking_v009, "SteamAPI_SteamMatchmaking_v009", PFN_SteamAPI_SteamMatchmaking_v009) \
    X(SteamNetworkingSockets_v012, "SteamAPI_SteamNetworkingSockets_SteamAPI_v012", PFN_SteamAPI_SteamNetworkingSockets_SteamAPI_v012) \
    X(SteamNetworkingUtils_v004, "SteamAPI_SteamNetworkingUtils_SteamAPI_v004", PFN_SteamAPI_SteamNetworkingUtils_SteamAPI_v004) \
    X(SteamFriends_v017, "SteamAPI_SteamFriends_v017", PFN_SteamAPI_SteamFriends_v017) \
    X(SteamUser_v021, "SteamAPI_SteamUser_v021", PFN_SteamAPI_SteamUser_v021) \
    X(SteamUtils_v010, "SteamAPI_SteamUtils_v010", PFN_SteamAPI_SteamUtils_v010) \
    X(SteamApps_v008, "SteamAPI_SteamApps_v008", PFN_SteamAPI_SteamApps_v008) \
    X(SteamNetworkingMessage_t_Release, "SteamAPI_SteamNetworkingMessage_t_Release", PFN_SteamAPI_SteamNetworkingMessage_t_Release) \
    X(SteamNetworkingIdentity_SetSteamID64, "SteamAPI_SteamNetworkingIdentity_SetSteamID64", PFN_SteamAPI_SteamNetworkingIdentity_SetSteamID64) \
    X(SteamNetworkingIdentity_Clear, "SteamAPI_SteamNetworkingIdentity_Clear", PFN_SteamAPI_SteamNetworkingIdentity_Clear) \
    X(mm_RequestLobbyList, "SteamAPI_ISteamMatchmaking_RequestLobbyList", PFN_SteamAPI_ISteamMatchmaking_RequestLobbyList) \
    X(mm_AddRequestLobbyListStringFilter, "SteamAPI_ISteamMatchmaking_AddRequestLobbyListStringFilter", PFN_SteamAPI_ISteamMatchmaking_AddRequestLobbyListStringFilter) \
    X(mm_AddRequestLobbyListNumericalFilter, "SteamAPI_ISteamMatchmaking_AddRequestLobbyListNumericalFilter", PFN_SteamAPI_ISteamMatchmaking_AddRequestLobbyListNumericalFilter) \
    X(mm_AddRequestLobbyListFilterSlotsAvailable, "SteamAPI_ISteamMatchmaking_AddRequestLobbyListFilterSlotsAvailable", PFN_SteamAPI_ISteamMatchmaking_AddRequestLobbyListFilterSlotsAvailable) \
    X(mm_AddRequestLobbyListDistanceFilter, "SteamAPI_ISteamMatchmaking_AddRequestLobbyListDistanceFilter", PFN_SteamAPI_ISteamMatchmaking_AddRequestLobbyListDistanceFilter) \
    X(mm_AddRequestLobbyListResultCountFilter, "SteamAPI_ISteamMatchmaking_AddRequestLobbyListResultCountFilter", PFN_SteamAPI_ISteamMatchmaking_AddRequestLobbyListResultCountFilter) \
    X(mm_GetLobbyByIndex, "SteamAPI_ISteamMatchmaking_GetLobbyByIndex", PFN_SteamAPI_ISteamMatchmaking_GetLobbyByIndex) \
    X(mm_CreateLobby, "SteamAPI_ISteamMatchmaking_CreateLobby", PFN_SteamAPI_ISteamMatchmaking_CreateLobby) \
    X(mm_JoinLobby, "SteamAPI_ISteamMatchmaking_JoinLobby", PFN_SteamAPI_ISteamMatchmaking_JoinLobby) \
    X(mm_LeaveLobby, "SteamAPI_ISteamMatchmaking_LeaveLobby", PFN_SteamAPI_ISteamMatchmaking_LeaveLobby) \
    X(mm_InviteUserToLobby, "SteamAPI_ISteamMatchmaking_InviteUserToLobby", PFN_SteamAPI_ISteamMatchmaking_InviteUserToLobby) \
    X(mm_GetNumLobbyMembers, "SteamAPI_ISteamMatchmaking_GetNumLobbyMembers", PFN_SteamAPI_ISteamMatchmaking_GetNumLobbyMembers) \
    X(mm_GetLobbyMemberByIndex, "SteamAPI_ISteamMatchmaking_GetLobbyMemberByIndex", PFN_SteamAPI_ISteamMatchmaking_GetLobbyMemberByIndex) \
    X(mm_GetLobbyData, "SteamAPI_ISteamMatchmaking_GetLobbyData", PFN_SteamAPI_ISteamMatchmaking_GetLobbyData) \
    X(mm_SetLobbyData, "SteamAPI_ISteamMatchmaking_SetLobbyData", PFN_SteamAPI_ISteamMatchmaking_SetLobbyData) \
    X(mm_DeleteLobbyData, "SteamAPI_ISteamMatchmaking_DeleteLobbyData", PFN_SteamAPI_ISteamMatchmaking_DeleteLobbyData) \
    X(mm_GetLobbyDataCount, "SteamAPI_ISteamMatchmaking_GetLobbyDataCount", PFN_SteamAPI_ISteamMatchmaking_GetLobbyDataCount) \
    X(mm_GetLobbyDataByIndex, "SteamAPI_ISteamMatchmaking_GetLobbyDataByIndex", PFN_SteamAPI_ISteamMatchmaking_GetLobbyDataByIndex) \
    X(mm_GetLobbyMemberData, "SteamAPI_ISteamMatchmaking_GetLobbyMemberData", PFN_SteamAPI_ISteamMatchmaking_GetLobbyMemberData) \
    X(mm_SetLobbyMemberData, "SteamAPI_ISteamMatchmaking_SetLobbyMemberData", PFN_SteamAPI_ISteamMatchmaking_SetLobbyMemberData) \
    X(mm_SendLobbyChatMsg, "SteamAPI_ISteamMatchmaking_SendLobbyChatMsg", PFN_SteamAPI_ISteamMatchmaking_SendLobbyChatMsg) \
    X(mm_RequestLobbyData, "SteamAPI_ISteamMatchmaking_RequestLobbyData", PFN_SteamAPI_ISteamMatchmaking_RequestLobbyData) \
    X(mm_SetLobbyMemberLimit, "SteamAPI_ISteamMatchmaking_SetLobbyMemberLimit", PFN_SteamAPI_ISteamMatchmaking_SetLobbyMemberLimit) \
    X(mm_GetLobbyMemberLimit, "SteamAPI_ISteamMatchmaking_GetLobbyMemberLimit", PFN_SteamAPI_ISteamMatchmaking_GetLobbyMemberLimit) \
    X(mm_SetLobbyType, "SteamAPI_ISteamMatchmaking_SetLobbyType", PFN_SteamAPI_ISteamMatchmaking_SetLobbyType) \
    X(mm_SetLobbyJoinable, "SteamAPI_ISteamMatchmaking_SetLobbyJoinable", PFN_SteamAPI_ISteamMatchmaking_SetLobbyJoinable) \
    X(mm_GetLobbyOwner, "SteamAPI_ISteamMatchmaking_GetLobbyOwner", PFN_SteamAPI_ISteamMatchmaking_GetLobbyOwner) \
    X(ns_CreateListenSocketP2P, "SteamAPI_ISteamNetworkingSockets_CreateListenSocketP2P", PFN_SteamAPI_ISteamNetworkingSockets_CreateListenSocketP2P) \
    X(ns_ConnectP2P, "SteamAPI_ISteamNetworkingSockets_ConnectP2P", PFN_SteamAPI_ISteamNetworkingSockets_ConnectP2P) \
    X(ns_AcceptConnection, "SteamAPI_ISteamNetworkingSockets_AcceptConnection", PFN_SteamAPI_ISteamNetworkingSockets_AcceptConnection) \
    X(ns_CloseConnection, "SteamAPI_ISteamNetworkingSockets_CloseConnection", PFN_SteamAPI_ISteamNetworkingSockets_CloseConnection) \
    X(ns_CloseListenSocket, "SteamAPI_ISteamNetworkingSockets_CloseListenSocket", PFN_SteamAPI_ISteamNetworkingSockets_CloseListenSocket) \
    X(ns_SetConnectionUserData, "SteamAPI_ISteamNetworkingSockets_SetConnectionUserData", PFN_SteamAPI_ISteamNetworkingSockets_SetConnectionUserData) \
    X(ns_GetConnectionUserData, "SteamAPI_ISteamNetworkingSockets_GetConnectionUserData", PFN_SteamAPI_ISteamNetworkingSockets_GetConnectionUserData) \
    X(ns_SendMessageToConnection, "SteamAPI_ISteamNetworkingSockets_SendMessageToConnection", PFN_SteamAPI_ISteamNetworkingSockets_SendMessageToConnection) \
    X(ns_GetConnectionInfo, "SteamAPI_ISteamNetworkingSockets_GetConnectionInfo", PFN_SteamAPI_ISteamNetworkingSockets_GetConnectionInfo) \
    X(ns_GetConnectionRealTimeStatus, "SteamAPI_ISteamNetworkingSockets_GetConnectionRealTimeStatus", PFN_SteamAPI_ISteamNetworkingSockets_GetConnectionRealTimeStatus) \
    X(ns_CreatePollGroup, "SteamAPI_ISteamNetworkingSockets_CreatePollGroup", PFN_SteamAPI_ISteamNetworkingSockets_CreatePollGroup) \
    X(ns_DestroyPollGroup, "SteamAPI_ISteamNetworkingSockets_DestroyPollGroup", PFN_SteamAPI_ISteamNetworkingSockets_DestroyPollGroup) \
    X(ns_SetConnectionPollGroup, "SteamAPI_ISteamNetworkingSockets_SetConnectionPollGroup", PFN_SteamAPI_ISteamNetworkingSockets_SetConnectionPollGroup) \
    X(ns_ReceiveMessagesOnPollGroup, "SteamAPI_ISteamNetworkingSockets_ReceiveMessagesOnPollGroup", PFN_SteamAPI_ISteamNetworkingSockets_ReceiveMessagesOnPollGroup) \
    X(nu_GetRelayNetworkStatus, "SteamAPI_ISteamNetworkingUtils_GetRelayNetworkStatus", PFN_SteamAPI_ISteamNetworkingUtils_GetRelayNetworkStatus) \
    X(nu_GetLocalTimestamp, "SteamAPI_ISteamNetworkingUtils_GetLocalTimestamp", PFN_SteamAPI_ISteamNetworkingUtils_GetLocalTimestamp) \
    X(nu_InitRelayNetworkAccess, "SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess", PFN_SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess) \
    X(fr_GetPersonaName, "SteamAPI_ISteamFriends_GetPersonaName", PFN_SteamAPI_ISteamFriends_GetPersonaName) \
    X(fr_GetPersonaState, "SteamAPI_ISteamFriends_GetPersonaState", PFN_SteamAPI_ISteamFriends_GetPersonaState) \
    X(fr_GetFriendCount, "SteamAPI_ISteamFriends_GetFriendCount", PFN_SteamAPI_ISteamFriends_GetFriendCount) \
    X(fr_GetFriendByIndex, "SteamAPI_ISteamFriends_GetFriendByIndex", PFN_SteamAPI_ISteamFriends_GetFriendByIndex) \
    X(fr_GetFriendPersonaState, "SteamAPI_ISteamFriends_GetFriendPersonaState", PFN_SteamAPI_ISteamFriends_GetFriendPersonaState) \
    X(fr_GetFriendPersonaName, "SteamAPI_ISteamFriends_GetFriendPersonaName", PFN_SteamAPI_ISteamFriends_GetFriendPersonaName) \
    X(fr_GetFriendGamePlayed, "SteamAPI_ISteamFriends_GetFriendGamePlayed", PFN_SteamAPI_ISteamFriends_GetFriendGamePlayed) \
    X(fr_GetPlayerNickname, "SteamAPI_ISteamFriends_GetPlayerNickname", PFN_SteamAPI_ISteamFriends_GetPlayerNickname) \
    X(fr_GetFriendRichPresence, "SteamAPI_ISteamFriends_GetFriendRichPresence", PFN_SteamAPI_ISteamFriends_GetFriendRichPresence) \
    X(fr_RequestFriendRichPresence, "SteamAPI_ISteamFriends_RequestFriendRichPresence", PFN_SteamAPI_ISteamFriends_RequestFriendRichPresence) \
    X(fr_InviteUserToGame, "SteamAPI_ISteamFriends_InviteUserToGame", PFN_SteamAPI_ISteamFriends_InviteUserToGame) \
    X(us_BLoggedOn, "SteamAPI_ISteamUser_BLoggedOn", PFN_SteamAPI_ISteamUser_BLoggedOn) \
    X(us_GetSteamID, "SteamAPI_ISteamUser_GetSteamID", PFN_SteamAPI_ISteamUser_GetSteamID) \
    X(ut_GetServerRealTime, "SteamAPI_ISteamUtils_GetServerRealTime", PFN_SteamAPI_ISteamUtils_GetServerRealTime) \
    X(ut_GetIPCountry, "SteamAPI_ISteamUtils_GetIPCountry", PFN_SteamAPI_ISteamUtils_GetIPCountry) \
    X(ut_GetAppID, "SteamAPI_ISteamUtils_GetAppID", PFN_SteamAPI_ISteamUtils_GetAppID) \
    X(ap_GetCurrentGameLanguage, "SteamAPI_ISteamApps_GetCurrentGameLanguage", PFN_SteamAPI_ISteamApps_GetCurrentGameLanguage) \
    X(ap_GetAppBuildId, "SteamAPI_ISteamApps_GetAppBuildId", PFN_SteamAPI_ISteamApps_GetAppBuildId)

#endif /* SR4_STEAM_IMPORTS_H */
