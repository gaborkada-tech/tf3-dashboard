recordDef = true

global record LoanUtil
	maximalObtainableLoans : integer

	createSmallLoan : function() : Loan
	createMediumLoan : function() : Loan
	createLargeLoan : function() : Loan
	createExtraLargeLoan : function() : Loan
	createAvailableLoans : function() : {Loan}
	createNewObtainedLoan : function(Loan, integer) : Loan
	getDurationInMonths : function(integer) : integer
	getMonthlyLoanAndInterestWithErrors : function(integer, integer, number) : integer, integer, integer, integer
	getMonthlyPaymentRounded : function(integer, integer, number, integer) : integer
	getAnnualPaymentRounded : function(integer, integer, number) : integer
	getPaymentRoundedPerMinute : function(integer, integer, number) : integer
	getPaymentLeftoverRounded : function(integer, integer, number, integer, integer) : integer
	getFullLoanAndInterestPayBack : function(Loan) : integer, integer
	isEqual : function({Loan}, {Loan}) : boolean
	makeLoan : function(integer, integer) : JournalEntry
	makeInterest : function(integer, integer) : JournalEntry
end

recordDef = false
