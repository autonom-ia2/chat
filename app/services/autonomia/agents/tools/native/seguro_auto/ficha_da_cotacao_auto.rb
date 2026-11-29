# O QUE A COTAÇÃO DE AUTO GUARDA DO PEDIDO do Seguro Auto Justos (#3273, T12; extraído da `SeguroAuto::Cotacao` na
# correção 1). Sem IO além do `update!` do contato.
#
# DADO PESSOAL (C8): CPF, o identificador do carro, CEPs, nome, nascimento e sexo achados pelo CPF, o condutor, e-mail e
# telefone vão só em `dados_pessoais` (coluna cifrada). Da placa e do chassi que o cliente deu, só o identificador pelo
# qual a Justos achou o carro (`veiculo['origem']`, T12 correção 1); a placa e o chassi que a própria consulta devolveu
# vão em `placa_da_justos` e `chassi_da_justos` (T13 correção 1), para a `PropostaNoMesmoCarro` reconhecer o carro achado
# pela placa numa cotação e pelo chassi em outra. As condições (jsonb) não levam dado pessoal.
module Autonomia::Agents::Tools::Native::SeguroAuto::FichaDaCotacaoAuto
  Veiculo = Autonomia::Agents::Tools::Native::SeguroAuto::VeiculoDoAuto
  CONTATO = %w[email telefone].freeze
  INICIO = 'inicio_vigencia'.freeze
  PLACA_DA_JUSTOS = 'placa_da_justos'.freeze
  CHASSI_DA_JUSTOS = 'chassi_da_justos'.freeze

  module_function

  # `pedido`: o `PedidoDoAuto`; `pessoas`: `{ insured:, condutor: }` da `Cotacao`; `veiculo` e `identificadores`
  # (`{ 'placa', 'chassi' }` da consulta): os do `VeiculoDoAuto.resolver`.
  def dados_pessoais(pedido, pessoas, veiculo, identificadores)
    insured = pessoas[:insured]
    dados = { 'cpf' => pedido.cpf, veiculo['origem'] => identificador(pedido, veiculo), 'cep_residencia' => pedido.cep_residencia,
              'cep_pernoite' => pedido.cep_pernoite, 'nome' => insured['legal_name'], 'nascimento' => insured['birth_date'],
              'sexo' => insured['gender'], 'condutor_principal' => condutor(pessoas[:condutor]),
              PLACA_DA_JUSTOS => identificadores['placa'], CHASSI_DA_JUSTOS => identificadores['chassi'] }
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
      'leilao' => pedido.leilao?, INICIO => pedido.contato[INICIO],
      'personalizado_recusado' => personalizado_recusado }
  end

  # O mesmo pedido de novo (mesma chave) com e-mail, telefone ou início da vigência que a cotação ainda não tem (T12
  # correções 1 e 2): grava só os campos que vieram e estavam vazios (o contato em `dados_pessoais`, o início em
  # `condicoes`), sem chamar a Justos e fora de transação (o `update!` abre a dele). Nunca troca um valor já guardado.
  # -> a cotação (a mesma, ou a gravada).
  def completar_contato!(cotacao, pedido)
    dados = cotacao.dados_pessoais.to_h
    condicoes = cotacao.condicoes.to_h
    contato = vazios(dados, pedido.contato.slice(*CONTATO))
    inicio = vazios(condicoes, pedido.contato.slice(INICIO))
    return cotacao if contato.empty? && inicio.empty?

    cotacao.update!(dados_pessoais: dados.merge(contato), condicoes: condicoes.merge(inicio))
    cotacao
  end

  # Os que vieram e não estão guardados.
  def vazios(guardados, vindos)
    vindos.compact.reject { |campo, _valor| guardados[campo].present? }
  end
end
