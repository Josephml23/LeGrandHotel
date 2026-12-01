# ── Control de costo: presupuesto del grupo de recursos con alerta por correo ──
# Equivale a un AWS Budget. Umbral bajo (por defecto 10 USD) para avisar temprano. Avisa al 80 % del gasto
# previsto y al 100 % del real. Solo se crea si budget_email tiene valor.
#
# Nota: en algunas suscripciones (p. ej. Azure for Students) la API de presupuestos puede estar limitada o el
# usuario no tener permiso de Cost Management. Si el apply falla aquí, pon budget_email = "" y crea el
# presupuesto a mano en el portal: Cost Management + Billing → Budgets. (Ver README, "Limitaciones".)
resource "azurerm_consumption_budget_resource_group" "main" {
  count             = var.budget_email != "" ? 1 : 0
  name              = "${local.name}-budget"
  resource_group_id = azurerm_resource_group.main.id

  amount     = var.budget_limit_usd
  time_grain = "Monthly"

  time_period {
    start_date = var.budget_start_date
    end_date   = var.budget_end_date
  }

  notification {
    enabled        = true
    threshold      = 80
    operator       = "GreaterThan"
    threshold_type = "Forecasted"
    contact_emails = [var.budget_email]
  }

  notification {
    enabled        = true
    threshold      = 100
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = [var.budget_email]
  }
}
