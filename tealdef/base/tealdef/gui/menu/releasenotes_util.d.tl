recordDef = true

global record ReleaseNotesUtil
	createElement : function(info : ReleaseNoteData.InfoItem, ref? : ReactRefWrap) : TreeNodeId
	createElements : function(releaseNotes : ReleaseNoteData) : {TreeNodeId}

	createEmpty : function() : TreeNodeId
end

recordDef = false
