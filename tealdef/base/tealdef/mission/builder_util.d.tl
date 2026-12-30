recordDef = true

global record BuilderUtil
	anglediff: function(alpha: number, beta: number) : number
	closeEnough: function(transf: Mat4f, goal: Vec2f, tol?: number) : boolean
	segments2nodes: function(segments: { Proposal.SegmentAndEntity }, newnodes?: { Proposal.NodeAndEntity }): { Engine.Entity : Engine.Component.BaseNode }
end

recordDef = false
