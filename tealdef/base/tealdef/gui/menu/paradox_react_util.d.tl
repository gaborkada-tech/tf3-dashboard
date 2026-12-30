recordDef = true

global record ParadoxReactUtil
	record DatePickerParams
		value : string
		onValueChange : function(string)
	end
	DatePicker : Recipe<DatePickerParams>

	record PdxAccountLoginParams
		onProceed : function()
		onStart : function()
		onAbort : function()
		wc : ReactRefWrapApiT<Builtin.WindowContainerDelegateParam, Builtin.WindowAPI>
	end
	PdxAccountLogin : Recipe<PdxAccountLoginParams>

	PdxAccountName : Recipe0

	record PdxLinkButtonParams
		wc : ReactRefWrapApiT<Builtin.WindowContainerDelegateParam, Builtin.WindowAPI>
	end
	PdxLinkButton : Recipe<PdxLinkButtonParams>

	record PdxRenameProfileButtonParams
		wc : ReactRefWrapApiT<Builtin.WindowContainerDelegateParam, Builtin.WindowAPI>
		onStart : function()
		onEnd : function()
	end
	PdxRenameProfileButton : Recipe<PdxRenameProfileButtonParams>
		
	getLinkText : function(linkState : PdxThirdPartyLinkState) : string

	getAutoLoginPromptStateText : function() : string

	getErrorMessageAndField : function(err : PdxErrorCodes) : string, string
end

recordDef = false
