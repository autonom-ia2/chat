# OS PARÂMETROS DE `cotar_seguro_auto` (#3273, T12), fora da ferramenta só pelo tamanho. Todos opcionais no strict mode
# (`'required' => false` = tipo `[x, 'null']`, `Native::Base#objeto`): a instrução manda chamar só com a placa (R-P25) e
# com `fora_do_perfil` sem os outros dados (R-P24), e dado ausente vai como null, nunca inventado (T16 correção 1). Quem
# confere o que falta é o servidor (`PedidoDoAuto`), que devolve `faltando`.
#
# O modelo interpreta o cliente e preenche campos estruturados (enum, inteiro, booleano); nenhum texto livre do cliente
# é interpretado no servidor.
module Autonomia::Agents::Tools::Native::SeguroAuto::ParametrosDaCotacaoAuto
  PedidoDoAuto = Autonomia::Agents::Tools::Native::SeguroAuto::PedidoDoAuto

  def self.opcional(nome, tipo, descricao, **extra)
    { 'name' => nome, 'type' => tipo, 'required' => false, 'description' => descricao, **extra.transform_keys(&:to_s) }
  end

  EM_MIL = 'Em mil reais, como texto: "100" = R$ 100 mil; "maximo" = o maior disponível. Só quando o cliente pediu.'.freeze

  COBERTURAS = [
    opcional('danos_materiais', 'string', "Danos materiais a terceiros. #{EM_MIL}"),
    opcional('danos_corporais', 'string', "Danos corporais a terceiros. #{EM_MIL}"),
    opcional('danos_morais', 'string', "Danos morais. #{EM_MIL}"),
    opcional('morte_e_invalidez', 'string', "Morte e invalidez dos ocupantes. #{EM_MIL}"),
    opcional('colisao', 'string', 'Colisão: perda_total (só perda total), majorada, basica ou reduzida (a franquia), ou maximo.',
             enum: %w[perda_total majorada basica reduzida maximo]),
    opcional('carro_reserva', 'string', 'Carro reserva em dias, como texto: "30" = 30 dias; "maximo" = o maior disponível.'),
    opcional('incendio', 'string', 'Incêndio: perda_total ou total_e_parcial.', enum: %w[perda_total total_e_parcial]),
    opcional('vidros', 'boolean', 'true põe a assistência de vidros; false tira.'),
    opcional('lataria', 'boolean', 'true põe a assistência de lataria e pintura; false tira.'),
    opcional('buracos', 'boolean', 'true põe a assistência contra buracos; false tira.'),
    opcional('residencial', 'boolean', 'true põe a assistência residencial; false tira.')
  ].freeze

  CONDUTOR = [
    opcional('cpf', 'string', 'CPF de quem dirige mais.'),
    opcional('parentesco', 'string', 'O que essa pessoa é do segurado.', enum: PedidoDoAuto::PARENTESCOS),
    opcional('nome', 'string', 'Só quando a ferramenta pediu: nome completo do condutor.'),
    opcional('data_nascimento', 'string', 'Só quando a ferramenta pediu: nascimento do condutor, AAAA-MM-DD.'),
    opcional('sexo', 'string', 'Só quando a ferramenta pediu: sexo do condutor, como no documento.', enum: %w[M F])
  ].freeze

  LISTA = [
    opcional('placa', 'string', 'Placa do carro. Ela basta para a primeira chamada.'),
    opcional('chassi', 'string', 'Chassi, quando o cliente não tem a placa ou ela não foi achada.'),
    opcional('cpf', 'string', 'CPF do segurado (o dono do seguro).'),
    opcional('cep_pernoite', 'string', 'CEP de onde o carro dorme.'),
    opcional('cep_residencia', 'string', 'CEP de onde o segurado mora, só se for outro; sem ele vale o do pernoite.'),
    opcional('ja_tem_seguro', 'boolean', 'Se o carro já tem seguro hoje.'),
    opcional('seguradora_anterior_codigo', 'integer', 'Renovação: o código da seguradora atual, da lista `seguradoras` que a ' \
                                                      'ferramenta devolveu.'),
    opcional('classe_de_bonus', 'integer', 'Renovação: a classe de bônus (0 a 10), como está na apólice.'),
    opcional('codigo_ci', 'string', 'Renovação: o código CI da apólice atual, quando aparecer.'),
    opcional('versao_fipe', 'integer', 'O número da versão que o cliente escolheu na lista `versoes`.'),
    opcional('zero_km', 'boolean', 'Só quando a ferramenta perguntou: se o carro é 0 km.'),
    opcional('alguem_menor_de_24_dirige', 'boolean', 'true só quando o cliente contou que alguém com menos de 24 anos dirige.'),
    opcional('condutor_principal', 'object', 'Só quando outra pessoa dirige o carro mais que o segurado.',
             properties: CONDUTOR),
    opcional('leilao', 'boolean', 'true só quando o cliente contou que o carro veio de leilão.'),
    opcional('modificado', 'boolean', 'true só quando o cliente contou que o carro tem modificação.'),
    opcional('fora_do_perfil', 'string', 'Só quando o cliente contou: o carro é de aplicativo, táxi, elétrico, blindado, ' \
                                         'tem kit gás (gnv), ou o segurado é pessoa politicamente exposta (pep).',
             enum: PedidoDoAuto::PERFIS),
    opcional('nome', 'string', 'Só quando a ferramenta pediu: nome completo do segurado.'),
    opcional('data_nascimento', 'string', 'Só quando a ferramenta pediu: nascimento do segurado, AAAA-MM-DD.'),
    opcional('sexo', 'string', 'Só quando a ferramenta pediu: sexo do segurado, como no documento.', enum: %w[M F]),
    opcional('coberturas', 'object', 'Só o que o cliente pediu diferente do plano; o resto fica como está.',
             properties: COBERTURAS),
    opcional('plano', 'string', 'Plano pronto que o cliente pediu pelo nome, só na primeira cotação (depois, troque com ' \
                                'escolher_plano_seguro_auto); com `coberturas`, o personalizado parte dele.',
             enum: Autonomia::Agents::Tools::Native::SeguroAuto::PlanosDoAuto::CHAVES.values),
    opcional('manter_plano', 'string', 'Ao cotar de novo (dado novo ou cotação vencida): a chave do plano que o cliente ' \
                                       'escolheu na cotação anterior (completo, terceiros, roubo_e_furto, personalizado ' \
                                       'ou ajuste_N).'),
    opcional('email', 'string', 'E-mail do cliente, se ele já deu (fica guardado para a proposta).'),
    opcional('telefone', 'string', 'Telefone com DDD, se ele já deu (fica guardado para a proposta).'),
    opcional('inicio_vigencia', 'string', 'Início do seguro, AAAA-MM-DD, se ele já disse.')
  ].freeze
end
