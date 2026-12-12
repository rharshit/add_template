# Design - workspace

The workspace root has **no user interface of its own**: it holds rules, cross-product
documentation, and submodule pointers.

Each interface product keeps its own `DESIGN.md` at its own root, describing that product's
design language. See `product-template/DESIGN.md` for the template to copy, and
[`.cursor/rules/20-ui-design.mdc`](.cursor/rules/20-ui-design.mdc)
for the rule that governs it.

**Delete this file** if no product in this workspace has a user interface.

## Interface products

| Product | `DESIGN.md` |
|---------|----------|
| `<<FILL: PRODUCT_A>>` | `<<FILL: path, or "none - no user interface">>` |
| `<<FILL: PRODUCT_B>>` | `<<FILL: path, or "none - no user interface">>` |
