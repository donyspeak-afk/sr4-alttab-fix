/*
 * sr4_eos_imports.h - the 92 EOS SDK functions imported by sr_hv.exe (Steam app 206420,
 * build 10919019, ImageBase 0x140000000). GENERATED from the PE import table; do not
 * hand-edit. Each X(name, retkind, iat_rva):
 *   retkind I = 32-bit int return (EOS_EResult / EOS_Bool / int32)
 *           P = 64-bit pointer/handle or uint64 (EOS_NotificationId) return
 *           V = void
 * iat_rva is the RVA of the import slot inside sr_hv.exe (VA = 0x140000000 + rva).
 */
#ifndef SR4_EOS_IMPORTS_H
#define SR4_EOS_IMPORTS_H

#define SR4_EOS_IMPORT_LIST(X) \
    X(EOS_Connect_AddNotifyAuthExpiration,                 P, 0x1400110) \
    X(EOS_Platform_Tick,                                   V, 0x1400118) \
    X(EOS_Platform_GetAuthInterface,                       P, 0x1400120) \
    X(EOS_Platform_GetConnectInterface,                    P, 0x1400128) \
    X(EOS_Platform_GetUIInterface,                         P, 0x1400130) \
    X(EOS_Platform_GetFriendsInterface,                    P, 0x1400138) \
    X(EOS_Platform_GetPresenceInterface,                   P, 0x1400140) \
    X(EOS_Platform_GetUserInfoInterface,                   P, 0x1400148) \
    X(EOS_Platform_GetP2PInterface,                        P, 0x1400150) \
    X(EOS_Platform_GetAchievementsInterface,               P, 0x1400158) \
    X(EOS_Platform_GetDesktopCrossplayStatus,              I, 0x1400160) \
    X(EOS_Sessions_RegisterPlayers,                        I, 0x1400168) \
    X(EOS_Sessions_UnregisterPlayers,                      I, 0x1400170) \
    X(EOS_Sessions_SendInvite,                             I, 0x1400178) \
    X(EOS_Sessions_CreateSessionSearch,                    I, 0x1400180) \
    X(EOS_Sessions_AddNotifySessionInviteReceived,         P, 0x1400188) \
    X(EOS_Sessions_AddNotifySessionInviteAccepted,         P, 0x1400190) \
    X(EOS_Sessions_AddNotifyJoinSessionAccepted,           P, 0x1400198) \
    X(EOS_Sessions_CopySessionHandleByUiEventId,           I, 0x14001a0) \
    X(EOS_SessionDetails_CopyInfo,                         I, 0x14001a8) \
    X(EOS_SessionDetails_GetSessionAttributeCount,         I, 0x14001b0) \
    X(EOS_SessionDetails_CopySessionAttributeByIndex,      I, 0x14001b8) \
    X(EOS_SessionSearch_SetParameter,                      I, 0x14001c0) \
    X(EOS_SessionSearch_Find,                              I, 0x14001c8) \
    X(EOS_SessionSearch_GetSearchResultCount,              I, 0x14001d0) \
    X(EOS_SessionSearch_CopySearchResultByIndex,           I, 0x14001d8) \
    X(EOS_Auth_Login,                                      I, 0x14001e0) \
    X(EOS_Auth_Logout,                                     I, 0x14001e8) \
    X(EOS_Connect_QueryExternalAccountMappings,            I, 0x14001f0) \
    X(EOS_Auth_DeletePersistentAuth,                       I, 0x14001f8) \
    X(EOS_Auth_GetLoggedInAccountsCount,                   I, 0x1400200) \
    X(EOS_Auth_GetLoggedInAccountByIndex,                  P, 0x1400208) \
    X(EOS_Auth_CopyUserAuthToken,                          I, 0x1400210) \
    X(EOS_Logging_SetCallback,                             V, 0x1400218) \
    X(EOS_Logging_SetLogLevel,                             V, 0x1400220) \
    X(EOS_P2P_AddNotifyPeerConnectionRequest,              P, 0x1400228) \
    X(EOS_P2P_AddNotifyPeerConnectionClosed,               P, 0x1400230) \
    X(EOS_P2P_AcceptConnection,                            I, 0x1400238) \
    X(EOS_P2P_CloseConnections,                            I, 0x1400240) \
    X(EOS_P2P_GetNATType,                                  I, 0x1400248) \
    X(EOS_UI_AddNotifyDisplaySettingsUpdated,              P, 0x1400250) \
    X(EOS_Friends_QueryFriends,                            I, 0x1400258) \
    X(EOS_Friends_GetFriendsCount,                         I, 0x1400260) \
    X(EOS_Friends_GetFriendAtIndex,                        P, 0x1400268) \
    X(EOS_Friends_GetStatus,                               I, 0x1400270) \
    X(EOS_Achievements_UnlockAchievements,                 I, 0x1400278) \
    X(EOS_Presence_HasPresence,                            I, 0x1400280) \
    X(EOS_Presence_CopyPresence,                           I, 0x1400288) \
    X(EOS_Presence_CreatePresenceModification,             I, 0x1400290) \
    X(EOS_Presence_SetPresence,                            I, 0x1400298) \
    X(EOS_Presence_AddNotifyOnPresenceChanged,             P, 0x14002a0) \
    X(EOS_PresenceModification_SetData,                    I, 0x14002a8) \
    X(EOS_PresenceModification_DeleteData,                 I, 0x14002b0) \
    X(EOS_UserInfo_QueryUserInfo,                          I, 0x14002b8) \
    X(EOS_UserInfo_CopyUserInfo,                           I, 0x14002c0) \
    X(EOS_P2P_SendPacket,                                  I, 0x14002c8) \
    X(EOS_P2P_GetNextReceivedPacketSize,                   I, 0x14002d0) \
    X(EOS_P2P_ReceivePacket,                               I, 0x14002d8) \
    X(EOS_Connect_GetExternalAccountMapping,               P, 0x14002e0) \
    X(EOS_Connect_LinkAccount,                             I, 0x14002e8) \
    X(EOS_Connect_CreateUser,                              I, 0x14002f0) \
    X(EOS_Connect_Login,                                   I, 0x14002f8) \
    X(EOS_UserInfo_Release,                                V, 0x1400300) \
    X(EOS_SessionDetails_Info_Release,                     V, 0x1400308) \
    X(EOS_SessionDetails_Attribute_Release,                V, 0x1400310) \
    X(EOS_SessionSearch_Release,                           V, 0x1400318) \
    X(EOS_PresenceModification_Release,                    V, 0x1400320) \
    X(EOS_Presence_Info_Release,                           V, 0x1400328) \
    X(EOS_Auth_Token_Release,                              V, 0x1400330) \
    X(EOS_Platform_Release,                                V, 0x1400338) \
    X(EOS_Platform_Create,                                 P, 0x1400340) \
    X(EOS_Shutdown,                                        V, 0x1400348) \
    X(EOS_Initialize,                                      I, 0x1400350) \
    X(EOS_ByteArray_ToString,                              I, 0x1400358) \
    X(EOS_Sessions_JoinSession,                            I, 0x1400360) \
    X(EOS_Sessions_UpdateSessionModification,              I, 0x1400368) \
    X(EOS_SessionModification_AddAttribute,                I, 0x1400370) \
    X(EOS_SessionModification_SetJoinInProgressAllowed,    I, 0x1400378) \
    X(EOS_SessionModification_SetPermissionLevel,          I, 0x1400380) \
    X(EOS_Connect_UnlinkAccount,                           I, 0x1400388) \
    X(EOS_Sessions_DestroySession,                         I, 0x1400390) \
    X(EOS_Sessions_UpdateSession,                          I, 0x1400398) \
    X(EOS_Sessions_CreateSessionModification,              I, 0x14003a0) \
    X(EOS_Platform_GetSessionsInterface,                   P, 0x14003a8) \
    X(EOS_SessionModification_Release,                     V, 0x14003b0) \
    X(EOS_ProductUserId_FromString,                        P, 0x14003b8) \
    X(EOS_ProductUserId_ToString,                          I, 0x14003c0) \
    X(EOS_ProductUserId_IsValid,                           I, 0x14003c8) \
    X(EOS_EpicAccountId_FromString,                        P, 0x14003d0) \
    X(EOS_EpicAccountId_ToString,                          I, 0x14003d8) \
    X(EOS_Auth_LinkAccount,                                I, 0x14003e0) \
    X(EOS_EpicAccountId_IsValid,                           I, 0x14003e8)

#endif /* SR4_EOS_IMPORTS_H */
