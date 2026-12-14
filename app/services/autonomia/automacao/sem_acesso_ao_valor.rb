# O aviso do editor para a automação ligada por quem não pode ler um valor protegido que uma condição usa (#3477): o
# último anúncio clicado (`meta_ads_view`) ou o valor de venda (`sales_value_view`). Nesse caso a condição dá "não" em
# qualquer operador (Condicao), e o "Só se" do gatilho nem deixa a automação começar, sem deixar nada no histórico. Quem
# abre o editor precisa saber antes do cliente: o conserto é alguém com a permissão ligar a automação de novo.
#
# Só a automação ligada: a desligada será ligada por quem a ligar, e esse passo já confere a permissão (Receita).
module Autonomia::Automacao::SemAcessoAoValor
  module_function

  # Os valores protegidos usados em condição que quem ligou não lê, como a chave de `Valores::SEM_PERMISSAO`
  # (`anuncio_de_origem`, `valor_de_venda`); vazio = nada a avisar.
  def avisos(automacao)
    receita = automacao.versao_ativa&.receita
    return [] unless automacao.ativa? && receita.is_a?(Hash)

    quem = automacao.ligada_por && automacao.account.account_users.find_by(user_id: automacao.ligada_por.id)
    protegidos = ::Autonomia::Automacao::ValorSemCorrespondencia.folhas_da(receita).filter_map { |folha| folha.dig('campo', '$valor') }
    protegidos.uniq.filter_map do |caminho|
      ::Autonomia::Automacao::Valores::SEM_PERMISSAO[caminho]&.to_s unless ::Autonomia::Automacao::Valores.pode_ler?(caminho, quem)
    end
  end
end
