recordDef = true

global record FeedbackListUtil
	record FeedbackDialogParam
		enum SoundOnAccept
			"SellVehicle"
			"DeleteLine"
		end

		onAccept : function()
		acceptText : string
		soundOnAccept : SoundOnAccept
	end

	record CommandFeedback
		enum Mode
			"Info"
			"Warning"
			"Error"
			"Question"
		end
		time : number
		message : string
		mode : Mode
		dialogData : FeedbackDialogParam
		timeout : number
		id : number
		dismissible : boolean
	end

	record FeedBackViewerAPI
		addFeedback : function(
			message : string,
			mode? : string,
			dialogData? : FeedbackDialogParam,
			timeout? : number,
			id? : number,
			dismissible? : boolean)
		hasFeedback : function() : boolean
	end

	record FeedbackListParams end

	FeedbackList : RecipeWithApi<FeedbackListParams, FeedBackViewerAPI>
end

recordDef = false
