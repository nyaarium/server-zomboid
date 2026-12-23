-- Test file. Loads before the patch: holds back OnTick handlers and counts horde orders that reach the mod.
TestTicks = {}
TestTickAdd = Events.OnTick.Add
Events.OnTick.Add = function(handler) table.insert(TestTicks, handler) end

-- The patch replaces this function. A call that still arrives here was not blocked.
TestOrders = 0
ExtractionMode.HordePursuit.issue = function() TestOrders = TestOrders + 1 end
