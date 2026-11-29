# O QUE A COTAÇÃO DE AUTO GUARDA DO PEDIDO do Seguro Auto Justos (#3273, T12; extraído da `SeguroAuto::Cotacao` na
# correção 1). Sem IO além do `update!` do contato.
#
# DADO PESSOAL (C8): CPF, o identificador do carro, CEPs, nome, nascimento e sexo achados pelo CPF, o condutor, e-mail e
# telefone vão só em `dados_pessoais` (coluna cifrada). Da placa e do chassi, só o identificador pelo qual a Justos achou
# o carro (`veiculo['origem']`, T12 correção 1). As condições (jsonb) não levam dado pessoal.
module Autonomia::Agents::Tools::Native::SeguroAuto::FichaDaCotacaoAuto
  Veiculo = Autonomia::Agents::Tools::Native::SeguroAuto::VeiculoDoAuto
  CONTATO = %w[email telefone].freeze

  module_function

  # `pedido`: o `PedidoDoAuto`; `pessoas`: `{ insured:, condutor: }` da `Cotacao`; `veiculo`: o do `VeiculoDoAuto`.
  def dados_pessoais(pedido, pessoas, veiculo)
    insured = pessoas[:insured]
    dados = { 'cpf' => pedido.cpf, veiculo['origem'] => identificador(pedido, veiculo), 'cep_residencia' => pedido.cep_residencia,
              'cep_pernoite' => pedido.cep_pernoite, 'nome' => insured['legal_name'], 'nascimento' => insured['birth_date'],
              'sexo' => insured['gender'], 'condutor_principal' => condutor(pessoas[:condutor]) }
    dados.merge(pedido.contato.slice(*CONTATO)).compact
  end

  def identificador(pedido, veiculo)
    veiculo['origem'] == Veiculo::ORIGEM_PLACA ? pedido.placa : pedido.chassi
  end

  def condutor(dados)
    return if dados.nil?

    pessoa = dados['pessoa']
    { 'cpf' => pessoa['cpf_cnpj'], 'nome' => pessoa['legal_name'], 'nascimento' => pessoa['birth_date'],
      'sexo' => pessoa['gender'], 'parentesco' => dados['parentesco'] }
  end

  # `personalizado_recusado`: o personalizado foi montado e a Justos recusou o preço dele (o resumo avisa o modelo).
  def condicoes(pedido, renovacao, under_24, personalizado_recusado)
    { 'renovacao' => renovacao['renovacao'], 'insurer_code' => renovacao['insurer_code'],
      'classe_de_bonus' => renovacao['classe_de_bonus'], 'codigo_ci' => pedido.codigo_ci, 'under_24' => under_24,
      'leilao' => pedido.leilao?, 'inicio_vigencia' => pedido.contato['inicio_vigencia'],
      'personalizado_recusado' => personalizado_recusado }
  end

  # O mesmo pedido de novo (mesma chave) com e-mail ou telefone que a cotação ainda não tem (T12 correção 1): grava só
  # os campos de contato que vieram e estavam vazios, sem chamar a Justos e fora de transação (o `update!` abre a dele).
  # Nunca troca um contato já guardado. -> a cotação (a mesma, ou a gravada).
  def completar_contato!(cotacao, pedido)
    guardados = cotacao.dados_pessoais.to_h
    novos = pedido.contato.slice(*CONTATO).compact.reject { |campo, _valor| guardados[campo].present? }
    return cotacao if novos.empty?

    cotacao.update!(dados_pessoais: guardados.merge(novos))
    cotacao
  end
end
