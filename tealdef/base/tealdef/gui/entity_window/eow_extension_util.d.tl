recordDef = true

global record EowExtensionUtil
	interface IEowWidgetsExtensionParams
		entityId : Engine.Entity
		ownershipState : OwnershipState

		gameCtx : GameContext

		showCalloutOnRightSide : boolean
		setCollapsibleExpanded : function(string, boolean)
		getCollapsibleExpanded : function(string)

		firstWidgetRef : ReactRefWrap
		lastWidgetRef : ReactRefWrap
	end

	enum OwnershipState
		"None"
		"Player"
		"Foreign"
	end

	useOwnershipStepState : function(entity : Engine.Entity) : ReactStateT<OwnershipState>
end

recordDef = false
