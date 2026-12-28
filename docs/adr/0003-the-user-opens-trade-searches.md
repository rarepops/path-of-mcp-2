---
status: accepted
---

# The tools build trade searches, and the user opens them

Two tools, `trade_search` and `trade_price`, used to send searches to the trade site from inside Path of Building, with the user's login. They are gone: `trade_query` builds the search and gives its link, and the user opens it in their own browser. Grinding Gear Games' terms of use (clause 7) forbid automated software on its website without its approval, its developer docs refuse access to website addresses they do not document, as the trade site's are, and a breach can end the accounts of the maker and of the users. The official Trader, which stays in the Items tab, does send such searches when the user clicks, with a login permission (`account:trade`) that is in no public list, so it seems to be given to that program; it says nothing about an AI, or about this fork.

A switch that is off by default was rejected, because the program would still have the feature. So no MCP file asks the trade site for anything, and a spec checks that. Filipe Cavalcante's repository, from which changes are merged now and then, still has these tools: leave them out.
