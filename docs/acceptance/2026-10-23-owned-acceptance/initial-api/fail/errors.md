# Acceptance failed

<repo>\scripts\tests/../owned_acceptance.lua:56: acceptance child exited with Windows code 1
stack traceback:
	[C]: in function 'assert'
	<repo>\scripts\tests/../owned_acceptance.lua:56: in function <<repo>\scripts\tests/../owned_acceptance.lua:44>
	[C]: in function 'xpcall'
	<repo>\scripts\tests/../owned_acceptance.lua:44: in function 'owned_acceptance.run'
	<repo>\scripts\tests\owned_acceptance_test.lua:13: in function <<repo>\scripts\tests\owned_acceptance_test.lua:9>
	[C]: in function 'xpcall'
	<repo>\scripts\tests\owned_acceptance_test.lua:9: in main chunk
	[C]: in ?

Only recorded original lifetimes were retired. Intermediate log text and final summary cannot override a failed Windows exit.
