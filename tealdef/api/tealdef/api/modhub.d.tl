recordDef = true

--- Contains all api definitions for the modhub interface.

--- Main Modhub interface
--- @category main
global record ModhubApi
	--- privileged api, not available to mods
	getBackendIDs : function() : {Modhub.BackendId}
	--- privileged api, not available to mods
	getBackendIdForSource : function(string) : Modhub.BackendId
	
	--- privileged api, not available to mods
	getUserInfo : function(Modhub.BackendId) : Modhub.UserInfo
	--- privileged api, not available to mods
	getDescription : function(Modhub.BackendId) : Modhub.Description
	--- privileged api, not available to mods
	getCapabilities : function(Modhub.BackendId) : Modhub.Capabilities
	--- privileged api, not available to mods
	getSortAndFilterOptions : function(Modhub.BackendId) : Modhub.SortAndFilterOptions

	--- privileged api, not available to mods
	requestEmailAuthCodeAsync : function (Modhub.BackendId, Modhub.EmailAuthCodeRequest, function(Modhub.AsyncResult<Modhub.EmailAuthCodeData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	authenticateUserEmailAsync : function (Modhub.BackendId, Modhub.AuthenticateUserEmailRequest, function(Modhub.AsyncResult<Modhub.AuthenticateUserEmailData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	getTermsOfUseAsync : function (Modhub.BackendId,  Modhub.TermsOfUseRequest, function(Modhub.AsyncResult<Modhub.TermsOfUseData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	authenticateUserExternalAsync : function (Modhub.BackendId, Modhub.AuthenticateUserExternalRequest, function(Modhub.AsyncResult<Modhub.AuthenticateUserExternalData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	logoutAsync : function (Modhub.BackendId, function(Modhub.AsyncResult<Modhub.LogoutData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	listModsAsync : function (Modhub.BackendId, Modhub.ListModsRequest, function(Modhub.AsyncResult<Modhub.ListModsData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	getModDetailsAsync : function (Modhub.BackendId, Modhub.GetModDetailsRequest, function(Modhub.AsyncResult<Modhub.ModDetailsData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	getModMediaAsync : function (Modhub.BackendId, Modhub.GetModMediaRequest, function(Modhub.AsyncResult<Modhub.ModMediaData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	getModRatingAsync : function (Modhub.BackendId, Modhub.GetModRatingRequest, function(Modhub.AsyncResult<Modhub.ModRatingData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	subscribeModAsync : function (Modhub.BackendId, Modhub.SubscribeModRequest, function(Modhub.AsyncResult<Modhub.SubscriptionData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	unsubscribeModAsync : function (Modhub.BackendId, Modhub.UnsubscribeModRequest, function(Modhub.AsyncResult<Modhub.SubscriptionData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	forceUninstallModAsync : function (Modhub.BackendId, Modhub.ForceUninstallModRequest, function(Modhub.AsyncResult<Modhub.ForceUninstallModData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	refreshAsync : function (Modhub.BackendId, function(Modhub.AsyncResult<Modhub.RefreshData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	specialRefreshModAsync : function (Modhub.BackendId, Modhub.SpecialRefreshModRequest, function(Modhub.AsyncResult<Modhub.SpecialRefreshModData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	restartModBackendAsync : function (Modhub.BackendId, function(Modhub.AsyncResult<Modhub.RestartModBackendData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	submitModRatingAsync : function (Modhub.BackendId, Modhub.SubmitModRatingRequest, function(Modhub.AsyncResult<Modhub.SubmitModRatingData>)) : Modhub.UniquePendingRequestId
	--- privileged api, not available to mods
	submitModReportAsync : function (Modhub.BackendId, Modhub.SubmitModReportRequest, function(Modhub.AsyncResult<Modhub.SubmitModReportData>)) : Modhub.UniquePendingRequestId

	--- privileged api, not available to mods
	setModManagementMode : function(Modhub.BackendId, Modhub.ModManagementMode)
	--- privileged api, not available to mods
	getModSubscriptionState : function(Modhub.BackendId, Modhub.ModId) : boolean
	--- privileged api, not available to mods
	getModInstallState : function(Modhub.BackendId, Modhub.ModId) : Modhub.InstallState
	--- privileged api, not available to mods
	getInstalledMods : function(Modhub.BackendId) : {Modhub.ModId}
	--- privileged api, not available to mods
	getModInstallInfo : function(Modhub.BackendId, Modhub.ModId) : Modhub.ModInstallInfo
	--- privileged api, not available to mods
	getModInfoForInstalledMod : function(Modhub.BackendId, Modhub.ModId) : Modhub.ModInfo
	--- privileged api, not available to mods
	getModInfoForSubscribedMod : function(Modhub.BackendId, Modhub.ModId) : Modhub.ModInfo
	--- privileged api, not available to mods
	getStorageInfo : function(Modhub.BackendId) : Modhub.StorageInfo
	--- privileged api, not available to mods
	getModManagementState : function(Modhub.BackendId) : Modhub.ModManagementState
	--- privileged api, not available to mods
	isInitialized : function(Modhub.BackendId) : boolean
	--- privileged api, not available to mods
	openExternalModPage : function(Modhub.BackendId, Modhub.ModId)
	--- privileged api, not available to mods
	openModhubInstallFolder : function(Modhub.BackendId)

	--- privileged api, not available to mods
	shouldRetryInstall : function(Modhub.BackendId) : boolean
	hasPendingSessionInvalidNotice : function(Modhub.BackendId) : boolean
	clearPendingSessionInvalidNotice : function(Modhub.BackendId)

	--- privileged api, not available to mods
	getModHubModIdForModId : function(Mod.ModId) : Modhub.ModId

	--- privileged api, not available to mods
	getModhubModIdForSavegame : function(Modhub.BackendId, SaveGameId) : Modhub.ModId
	--- privileged api, not available to mods
	setModhubModIdForSavegame : function(Modhub.BackendId, SaveGameId, Modhub.ModId)

	--- privileged api, not available to mods
	--- @return the staged mod's local id, and any extra metadata computed while staging.
	stageSavegame : function(SaveGameId, boolean, Modhub.BackendId, Modhub.ModId) : {Modhub.ModId, {string:any}}

	--- privileged api, not available to mods
	openTermsInBrowser : function(Modhub.BackendId)

	--- privileged api, not available to mods
	exportValidatorResult : function(result : Modhub.ModValidatorResult) : string
end

recordDef = false
