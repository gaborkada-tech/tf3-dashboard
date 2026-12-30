recordDef = true

--- Sound Transformation output, which contains user transformations of events and tracks from transformation lua scripts
global record SoundTransfOutput
	addTrack : function(soundTransfOutput : SoundTransfOutput, gain : number, pitch : number)
	addEvent : function(soundTransfOutput : SoundTransfOutput, event : string, gain : number, pitch : number)
	triggerEvent : function(soundTransfOutput : SoundTransfOutput, event : string, gain : number, pitch : number)
end

global record CustomUpdateScript
	updateFn : function(result : GainPitch, customParams : any, currentInfoParams : {string : {string : number}})
end
global record CustomUpdateEventScript
	updateFn : function(result : GainPitchTrigger, customParams : any, currentInfoParams : {string : {string : number}}, previousInfoParams : {string : {string : number}})
end

global record GainPitch
	gain : number
	pitch : number
end

global record GainPitchTrigger
	gain : number
	pitch : number
	trigger : boolean
end

global record SampleCurveParams
	gainCurve : { {number, number} }
	pitchCurve : { {number, number} }
	gainScriptingInfoKey : string
	gainParamName : string
	pitchScriptingInfoKey : string
	pitchParamName : string
end

recordDef = false
