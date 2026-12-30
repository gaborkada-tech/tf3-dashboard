recordDef = true

global record MissionDialogueData
	record CameraFrame
		angle: number
		fovY: number
		pitch: number
		position: Vec3f
		roll: number
		skyRotation: number
		speed: number
		time: number
	end

	record Fade
		duration: number
		fadeIn: number
		fadeOut: number
		time: number
	end

	record Subtitle
		duration: number
		text: string
		time: number
	end

	record VoiceOver
		fileName: string
		time: number
	end

	record Portrait
		duration: number
		path: string
		time: number
	end

	record DialogueData
		camera: {CameraFrame}
		fades: {Fade}
		music: string
		subtitles: {Subtitle}
		voiceOvers: {VoiceOver}
		portraits: {Portrait}
	end

	record InstructionData
		subtitle: string
		voiceOver: string
		portrait : string
		duration : number
	end
end

recordDef = false
