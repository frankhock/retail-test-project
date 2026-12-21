# Retail Inventory Tracking

The system tracks inventory availability and prices for products at stores.

## Language

**Tracking Event**

A dated record of an **Inventory Check**, a **Price Check**, or both, for the same product at the same store.

**Inventory Check**

An observation of whether a product is in stock at a store on a given date.

**Price Check**

An observation of a product's price at a store on a given date. It can occur independently of an **Inventory Check**.

**Out-of-stock streak**

A run of consecutive timestamps for the same product and store at which all **Inventory Checks** find the product out of stock. Any in-stock **Inventory Check** at a timestamp ends the streak.

**Inventory Alert**

An in-app notice for a product's brand when an **Out-of-stock streak** reaches two timestamps at a store.
