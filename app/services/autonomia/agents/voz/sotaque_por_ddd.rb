# O sotaque da região de quem liga (#3662): do DDD do telefone do contato para uma chave de Voz::Sotaque::BLOCOS. O mapa
# é o decidido pelo Rodrigo em 11/12/2026. O Nordeste vai por proximidade; Distrito Federal, Mato Grosso, Mato Grosso do
# Sul, Tocantins e o Norte não têm sotaque aqui e ficam no padrão (não estão no mapa).
# A gaveta das ligações mostra este mapa em palavras (i18n SOTAQUE.LISTA.<CHAVE>.REGIAO e REGIOES_DO_PADRAO): mudou
# aqui, mude lá.
module Autonomia::Agents::Voz::SotaquePorDdd
  BRASIL = '+55'.freeze
  DDDS = {
    # Rio Grande do Sul
    'porto_alegre' => %w[51 53 54 55],
    # Grande Florianópolis
    'florianopolis' => %w[48],
    # Paraná e o resto de Santa Catarina
    'curitiba' => %w[41 42 43 44 45 46 47 49],
    # São Paulo, capital e litoral
    'sao_paulo' => %w[11 12 13],
    # São Paulo, interior
    'piracicaba' => %w[14 15 16 17 18 19],
    'rio_de_janeiro' => %w[21 22 24],
    # Minas Gerais, Espírito Santo (27, 28) e Goiás (62, 64)
    'belo_horizonte' => %w[31 32 33 34 35 37 38 27 28 62 64],
    # Bahia e Sergipe (79)
    'salvador' => %w[71 73 74 75 77 79],
    # Pernambuco, Alagoas (82), Paraíba (83) e Rio Grande do Norte (84)
    'recife' => %w[81 87 82 83 84],
    # Ceará, Piauí (86, 89) e Maranhão (98, 99)
    'fortaleza' => %w[85 88 86 89 98 99]
  }.flat_map { |sotaque, ddds| ddds.map { |ddd| [ddd, sotaque] } }.to_h.freeze

  module_function

  # A chave do sotaque, ou nil: contato sem telefone visível (o `@lid` do WhatsApp), número de fora do Brasil ou DDD
  # sem sotaque no mapa.
  def do_contato(contact)
    DDDS[ddd(contact&.phone_number)]
  end

  # Os dois dígitos depois do +55 (o telefone do contato é sempre E.164).
  def ddd(telefone)
    numero = telefone.to_s
    numero.delete_prefix(BRASIL)[0, 2] if numero.start_with?(BRASIL)
  end
end
