# #3471: a automação que olha "a conversa está no horário de atendimento" (`conversa.no_horario`, HorarioDeAtendimento) numa
# caixa sem horário nenhum (nem calendário de CRM, nem horário de atendimento ligado) nunca vê "fora do horário": a caixa
# conta como sempre aberta (HorarioDaCaixa#aberta_agora nil). A tela deixava salvar e ligar sem dizer, e a equipe só
# descobriu pelo cliente.
#
# Devolve as caixas onde isso vale, para o editor avisar e mostrar o caminho até o horário da caixa. Não recusa: o horário
# se define na caixa, e a automação pode ser montada antes. Se a receita só pega uma caixa (filtro "caixa é"), só ela
# conta; senão, as da conta toda.
module Autonomia::Automacao::SemHorarioDeAtendimento
  CAMINHO = 'conversa.no_horario'.freeze
  CAIXA = 'conversa.caixa_id'.freeze

  module_function

  # [{ id:, nome: }] das caixas sem horário que a versão ativa da automação alcança; vazio = nada a avisar.
  def caixas(automacao)
    receita = automacao.versao_ativa&.receita
    return [] unless receita.is_a?(Hash) && le_o_horario?(receita)

    da_receita(receita, automacao.account).select { |caixa| ::Autonomia::Agents::Operate::HorarioDaCaixa.sem_horario?(caixa) }
                                          .map { |caixa| { id: caixa.id, nome: caixa.name } }
  end

  # Alguma condição (o "Só se" do gatilho, o "se" e o "esperar até") lê o horário de atendimento.
  def le_o_horario?(receita)
    passos = ::Autonomia::Automacao::Receita.new(receita, conta: nil, account_user: nil).passos
    condicoes = [*Array(receita.dig('gatilho', 'filtros')), *passos.filter_map { |passo| passo['condicao'] }]
    condicoes.any? { |condicao| ::Autonomia::Automacao::Condicao.caminhos(condicao).include?(CAMINHO) }
  end

  # O filtro do gatilho "a caixa é X" limita a automação a essa caixa.
  def da_receita(receita, conta)
    ids = Array(receita.dig('gatilho', 'filtros')).filter_map do |condicao|
      condicao['valor'] if condicao.dig('campo', '$valor') == CAIXA && condicao['op'] == 'igual'
    end
    ids.empty? ? conta.inboxes.order(:id) : conta.inboxes.where(id: ids).order(:id)
  end
end
