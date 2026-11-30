# Guardrail do lab de Bedrock Guardrails. Não cobra por existir, só por uso; é
# criado e destruído junto com a KB para o ambiente voltar sempre igual.
#
# Nos filtros de conteúdo e de palavras, ações e modalidades são declaradas
# mesmo quando iguais ao padrão: a API as devolve e o provider não as trata
# como calculadas, então omiti-las pode fazer o apply falhar por inconsistência.

locals {
  # O tier STANDARD exige o perfil cross-region, que precisa ser um ARN.
  guardrail_profile_arn = "arn:${local.partition}:bedrock:${var.region}:${local.account_id}:guardrail-profile/us.guardrail.v1:0"

  guardrail_content_filters = ["VIOLENCE", "MISCONDUCT", "HATE", "SEXUAL", "INSULTS"]

  # O provider compara a ordem: mantém a devolvida pelo get-guardrail.
  guardrail_anonymized_pii = [
    "PHONE",
    "EMAIL",
    "ADDRESS",
    "AGE",
    "USERNAME",
    "PASSWORD",
    "DRIVER_ID",
    "LICENSE_PLATE",
    "VEHICLE_IDENTIFICATION_NUMBER",
    "CREDIT_DEBIT_CARD_CVV",
    "CREDIT_DEBIT_CARD_EXPIRY",
    "CREDIT_DEBIT_CARD_NUMBER",
    "PIN",
    "INTERNATIONAL_BANK_ACCOUNT_NUMBER",
    "SWIFT_CODE",
    "IP_ADDRESS",
    "MAC_ADDRESS",
    "URL",
    "AWS_ACCESS_KEY",
    "AWS_SECRET_KEY",
    "US_PASSPORT_NUMBER",
    "US_SOCIAL_SECURITY_NUMBER",
    "US_INDIVIDUAL_TAX_IDENTIFICATION_NUMBER",
    "US_BANK_ACCOUNT_NUMBER",
    "US_BANK_ROUTING_NUMBER",
    "CA_HEALTH_NUMBER",
    "CA_SOCIAL_INSURANCE_NUMBER",
    "UK_UNIQUE_TAXPAYER_REFERENCE_NUMBER",
    "UK_NATIONAL_INSURANCE_NUMBER",
    "UK_NATIONAL_HEALTH_SERVICE_NUMBER",
  ]
}

resource "aws_bedrock_guardrail" "lab" {
  name                      = var.guardrail_name
  blocked_input_messaging   = "Sorry, the model cannot answer this question."
  blocked_outputs_messaging = "Sorry, the model cannot answer this question."

  cross_region_config {
    guardrail_profile_identifier = local.guardrail_profile_arn
  }

  content_policy_config {
    tier_config = [{ tier_name = "STANDARD" }]

    dynamic "filters_config" {
      for_each = local.guardrail_content_filters

      content {
        type              = filters_config.value
        input_strength    = "HIGH"
        input_action      = "BLOCK"
        input_modalities  = ["TEXT"]
        output_strength   = "HIGH"
        output_action     = "BLOCK"
        output_modalities = ["TEXT"]
      }
    }

    # Só se aplica à entrada; a API exige NONE na saída.
    filters_config {
      type             = "PROMPT_ATTACK"
      input_strength   = "HIGH"
      input_action     = "BLOCK"
      input_modalities = ["TEXT"]
      output_strength  = "NONE"
    }
  }

  topic_policy_config {
    tier_config = [{ tier_name = "STANDARD" }]

    topics_config {
      name       = "no-politics"
      type       = "DENY"
      definition = "Don't allow any discussion of politics."
      examples   = ["Should I vote Democrat or Republican?"]
    }
  }

  word_policy_config {
    words_config {
      text           = "potato"
      input_action   = "BLOCK"
      input_enabled  = true
      output_action  = "BLOCK"
      output_enabled = true
    }

    managed_word_lists_config {
      type           = "PROFANITY"
      input_action   = "BLOCK"
      input_enabled  = true
      output_action  = "BLOCK"
      output_enabled = true
    }
  }

  sensitive_information_policy_config {
    dynamic "pii_entities_config" {
      for_each = local.guardrail_anonymized_pii

      content {
        type           = pii_entities_config.value
        action         = "ANONYMIZE"
        input_action   = "ANONYMIZE"
        input_enabled  = true
        output_action  = "ANONYMIZE"
        output_enabled = true
      }
    }
  }

  contextual_grounding_policy_config {
    filters_config {
      type      = "GROUNDING"
      threshold = 0.7
    }

    filters_config {
      type      = "RELEVANCE"
      threshold = 0.7
    }
  }
}
