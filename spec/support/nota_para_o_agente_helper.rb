# #3606: a versão neutra que o job grava na nota da equipe (Autonomia::Agents::NotaParaOAgente), assinada como a do
# servidor, sem chamar o modelo. `fato: nil` é o "nada a usar".
module NotaParaOAgenteHelper
  def nota_neutralizada!(nota, fato)
    atributos = nota.content_attributes.to_h.merge(Autonomia::Agents::NotaParaOAgente::CHAVE =>
                                                     Autonomia::Agents::NotaParaOAgente.versao(nota, 'fato' => fato))
    nota.update_columns(content_attributes: atributos) # rubocop:disable Rails/SkipsModelValidations
    nota
  end

  # A caixa ganha um agente ativo com a opção de ler as notas da equipe (Agent#le_notas_da_equipe?) ligada ou não.
  def agente_que_le_notas!(inbox, le_notas: true)
    agente = criar_principal(inbox.account, nome: "Agente #{SecureRandom.hex(3)}",
                                            config: { 'with_knowledge' => false, Autonomia::Agents::Agent::NOTAS_DA_EQUIPE => le_notas })
    Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: inbox, account: inbox.account,
                                          agent_bot: create(:agent_bot, account: inbox.account))
    agente
  end
end

RSpec.configure { |config| config.include NotaParaOAgenteHelper }
