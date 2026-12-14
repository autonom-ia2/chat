# O COMBUSTÍVEL PELA FIPE (chat#3292, decisão do Rodrigo em 01/12/2026: não perguntar ao cliente). A consulta de placa
# do portal não diz o combustível, e o adapter mandava sempre flex: caminhão a diesel e carro elétrico saíam com preço
# de outro veículo. A placa diz o código FIPE e o ano-modelo; com eles, a consulta `preco` da fonte "Valor do carro
# (FIPE)" da plataforma diz o combustível. O caminho é o `Apoio` (cache da fonte, provedores em ordem), sem a
# ferramenta da conta: é a plataforma deduzindo um dado técnico, não o agente consultando.
#
# SÓ NO ENVIO, NÃO NA CONFERÊNCIA DO TURNO: quem chama é o `Veiculo` do job, que monta o pedido que vai ao portal. No
# turno o modelo espera, e o combustível não muda o que a conferência recusa.
#
# A ida sai pelo IP do servidor (`pelo_servidor!`), nunca pelo IP próprio da conta: uma recusa da FIPE não pode pôr de
# molho o IP que as outras ferramentas prontas da conta usam.
#
# SÓ O INEQUÍVOCO VAI. Gasolina e flex ficam de fora de propósito: a FIPE não separa com segurança o carro flex do só
# gasolina, e trocar o padrão flex do portal por gasolina num carro flex mudaria o preço para pior. Mais de um
# combustível no mesmo código e ano, linha sem combustível, combustível fora da tabela, tipo de veículo que não é carro,
# moto ou caminhão, ou a FIPE fora: nada vai, e fica o padrão.
class Autonomia::Insurance::CombustivelPelaFipe
  Fipe = Autonomia::FerramentasProntas::Fontes::Fipe
  ClienteHttp = Autonomia::FerramentasProntas::ClienteHttp

  # Segundos. Inteiro, como o prazo do CEP (`fontes/cep/referencia.rb`): é ele que vira o prazo de leitura do pedido.
  PRAZO = 5
  TAMANHO_DO_CODIGO = 7
  TIPO_DA_FIPE = { 'v' => 'carros', 'm' => 'motos', 'c' => 'caminhoes' }.freeze
  # Os códigos de `combustivel` no cálculo do portal (`knowledge/field-contracts.json` do adapter: 2 Álcool, 3 Diesel,
  # 5 Elétrico, 11 Híbrido). A chave é o nome da FIPE sem acento e em minúsculas.
  CODIGO_DO_PORTAL = { 'alcool' => 2, 'etanol' => 2, 'diesel' => 3, 'eletrico' => 5, 'hibrido' => 11 }.freeze

  def self.codigo(fipe_code:, ano:, tipo:, conta:)
    new(conta).codigo(fipe_code, ano, tipo)
  end

  def initialize(conta)
    @conta = conta
  end

  # -> o código do portal, ou nil quando não há certeza.
  def codigo(fipe_code, ano, tipo)
    codigo_fipe = formatado(fipe_code)
    tipo_da_fipe = TIPO_DA_FIPE[tipo.to_s]
    return if codigo_fipe.nil? || tipo_da_fipe.nil? || ano.to_i.zero?

    decidido(precos(codigo_fipe, ano.to_i, tipo_da_fipe).map { |preco| nome(preco['combustivel']) })
  rescue Autonomia::FerramentasProntas::Apoio::SemResposta => e
    Rails.logger.warn("[autonomia][insurance] combustivel pela fipe indisponivel account=#{@conta} #{e.motivos.inspect}")
    nil
  end

  private

  # Um só combustível em todas as linhas. Linha sem combustível deixa a resposta incerta, e incerto não vai.
  def decidido(nomes)
    return if nomes.empty? || nomes.include?(nil) || nomes.uniq.size > 1

    CODIGO_DO_PORTAL[nomes.first]
  end

  def precos(codigo_fipe, ano, tipo_da_fipe)
    pedido = { 'tipo' => tipo_da_fipe, 'codigo_fipe' => codigo_fipe, 'ano' => ano }
    Array(Autonomia::FerramentasProntas::Apoio.new(Fipe::FONTE, cliente).dados('preco', pedido)&.dig('precos'))
  end

  # "0050001" (como o portal devolve) -> "005000-1" (como a FIPE escreve).
  def formatado(fipe_code)
    digitos = fipe_code.to_s.delete('^0-9')
    "#{digitos[0, 6]}-#{digitos[6]}" if digitos.length == TAMANHO_DO_CODIGO
  end

  def nome(combustivel)
    I18n.transliterate(combustivel.to_s.unicode_normalize(:nfc)).downcase.strip.presence
  end

  def cliente
    ClienteHttp.new(hosts: Fipe::FONTE.hosts, prazo_final: ClienteHttp.agora + PRAZO, conta: @conta).tap do |cliente|
      cliente.pelo_servidor!(*Fipe::FONTE.hosts)
    end
  end
end
