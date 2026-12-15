# A LIBERAÇÃO SEM COBRANÇA DA PROSPECÇÃO (#3912, decisão 2 do Rodrigo, 15/12). A marca da Prospecção no super admin
# (`Prospecting::Config::INTERNAL_ATTR_KEY`) liga a Prospecção e é a liberação sem cobrança (`Contratados::Gratis.liberado?`
# a lê). Ligar e tirar passam por aqui, do botão da conta e da aba "Agentes cobrados", e o plano acompanha:
# - ligar: a marca, e o plano que já existe fica liberado. Sem plano, nenhum nasce: a marca basta;
# - tirar: a marca desligada. O plano `legado` sem aceite (o das contas atuais, que só registrava a liberação) sai, e a
#   conta volta a ser como antes do #3912: sem a marca e sem plano, a Prospecção sai da conta. O plano que começou de
#   verdade (oferta ou "Começar plano") só perde a liberação, e a conta passa a seguir o plano: dias grátis, pausa das
#   buscas novas e o OK.
# A conta fica travada na leitura e na gravação: duas ações ao mesmo tempo não gravam uma por cima da outra.
module Autonomia::Prospecting::Liberacao
  AGENTE = Autonomia::PlanoDeAgente::PROSPECCAO

  module_function

  def mudar!(account, ligar)
    account.with_lock do
      ligar ? Autonomia::Prospecting::Config.enable_for!(account) : Autonomia::Prospecting::Config.disable_for!(account)
      espelhar_no_plano(account, ligar)
    end
    account
  end

  # Tirar a liberação tira a Prospecção da conta? (sem plano, ou só com o plano que registrava a liberação). A janela do
  # super admin diz isso antes do toque.
  def sai_ao_tirar?(account)
    plano = Autonomia::PlanoDeAgente.de(account, AGENTE)
    plano.nil? || so_registro?(plano)
  end

  def espelhar_no_plano(account, ligar)
    plano = Autonomia::PlanoDeAgente.de(account, AGENTE)
    return if plano.nil?
    return plano.destroy! if !ligar && so_registro?(plano)

    plano.update!(liberado: ligar) unless plano.liberado? == ligar
  end

  def so_registro?(plano)
    plano.origem == 'legado' && !Autonomia::AceiteDeAgente.exists?(plano_id: plano.id)
  end
end
