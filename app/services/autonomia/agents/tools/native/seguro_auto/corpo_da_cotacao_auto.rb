# O CORPO V2 DE `POST /brokers/quote` do Seguro Auto Justos (#3273, T12), exatamente como `chamadas-testadas.md` passo 5
# (provado em produção em 28/11): código FIPE e ano do modelo SEMPRE da consulta do veículo (R3), `birth_date` em
# aaaa-mm-dd (já no `insured` do `Segurado`), uso pessoal, sem modificação (o carro modificado nem chega aqui, R-P24),
# `previous_bonus` em texto e a comissão do acesso da corretora (`comissao_efetiva`, R5). Só o identificador pelo qual a
# Justos achou o carro (`veiculo['origem']`) vai preenchido; o outro vai como "", como no corpo provado (T12 correção 1).
# Sem IO.
#
# O CONDUTOR PRINCIPAL (`main_driver`): forma da documentação v2 da Justos (`.superpowers/sdd/justos/api-v2-mapa.md`,
# seções 7 e 9: `main_driver{cpf, legal_name, social_name, gender, birth_date, relationship}`), provada em 29/11 com
# `relationship` "other" (chamada real autorizada; `chamadas-testadas.md`, seção 29/11): a Justos aceitou (200), gravou o
# `relationship` e montou o `user` a partir do condutor. Chamadas 3 e 4 de 29/11: o preço segue o `main_driver`
# (condutora de 20 anos, +21% no Completo), e `under_24` true com o condutor principal jovem não soma (mesmo preço, sem
# cobrança dupla). Só vai quando outra pessoa dirige mais; sem ele a Justos usa o segurado.
module Autonomia::Agents::Tools::Native::SeguroAuto::CorpoDaCotacaoAuto
  Veiculo = Autonomia::Agents::Tools::Native::SeguroAuto::VeiculoDoAuto
  USO_PESSOAL = 'personal'.freeze
  SEM_BONUS = '0'.freeze

  module_function

  # `pedido`: o `PedidoDoAuto`; `veiculo`: o do `VeiculoDoAuto`; `insured`: o do `Segurado`; `condutor`: o hash do
  # `Segurado` do condutor com o `parentesco`, ou nil; `renovacao`: `{ 'renovacao', 'insurer_code', 'classe_de_bonus' }`.
  def montar(pedido:, veiculo:, insured:, condutor:, renovacao:, under_24:, comissao:) # rubocop:disable Metrics/ParameterLists
    corpo = { 'plate' => identificador(veiculo, Veiculo::ORIGEM_PLACA, pedido.placa),
              'chassis' => identificador(veiculo, Veiculo::ORIGEM_CHASSI, pedido.chassi),
              'vehicle_fipe_code' => veiculo['fipe_code'], 'vehicle_model_year' => veiculo['ano_modelo'],
              'is_zero_km' => veiculo['zero_km'] == true,
              'is_auction' => pedido.leilao?, 'car_modifications' => false, 'insured' => insured,
              'vehicle_overnight_cep' => pedido.cep_pernoite, 'vehicle_use' => USO_PESSOAL, 'under_24' => under_24,
              'broker_commission_percentage' => comissao }.merge(apolice(renovacao))
    condutor ? corpo.merge('main_driver' => main_driver(condutor)) : corpo
  end

  # O identificador só quando foi por ele que o carro foi achado; senão "" (o corpo provado manda "" no que não vai).
  def identificador(veiculo, origem, valor)
    veiculo['origem'] == origem ? valor : ''
  end

  # Renovação: segurado, a classe de bônus como está na apólice e o código da seguradora da lista da Justos. Seguro novo
  # (inclusive quem tem seguro e não deu a apólice): sem bônus e sem seguradora.
  def apolice(renovacao)
    return { 'is_insured' => false, 'previous_bonus' => SEM_BONUS, 'insurer_code' => nil } unless renovacao['renovacao']

    { 'is_insured' => true, 'previous_bonus' => renovacao['classe_de_bonus'].to_s, 'insurer_code' => renovacao['insurer_code'] }
  end

  # O `Segurado` do condutor devolve `cpf_cnpj` (a forma do `insured`); no `main_driver` a chave é `cpf`.
  def main_driver(condutor)
    pessoa = condutor.fetch('pessoa')
    { 'cpf' => pessoa['cpf_cnpj'], 'legal_name' => pessoa['legal_name'], 'social_name' => pessoa['social_name'],
      'gender' => pessoa['gender'], 'birth_date' => pessoa['birth_date'], 'relationship' => condutor.fetch('parentesco') }
  end
end
