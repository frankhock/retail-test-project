# Store inventory and price checks on tracking events

Store one tracking event per accepted CSV record. The record can carry inventory, price, or both at the supplied store, product, and date. A shared record stores the common fields once when a source row supplies both checks. Separate tables would isolate the histories. Explicit scopes give the stock views, price history, and future inventory alerts the observations each needs.
