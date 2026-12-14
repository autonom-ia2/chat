# O QUE FALTA para cotar o Seguro Auto Justos (#3273): a resposta das peças que conferem o pedido (`VeiculoDoAuto`,
# `Segurado`, `PedidoDoAuto`) quando a cotação não pode seguir. A ferramenta transforma em recusa com o CÓDIGO LITERAL,
# uma chamada por motivo (`when 'versao_fipe' then recusar('versao_fipe', falta.texto, faltando: falta.faltando)`), e
# junta `extra` ao retorno. Nunca `recusar(falta.codigo, ...)`: a varredura de recusas conta um código dinâmico como uma
# saída só, com um gatilho só, e os outros motivos ficariam sem gatilho no `recusa_registro_spec` (e fora da regra 2 do
# `recusa_guarda_spec`, que só confere código literal contra o catálogo).
#
# - `codigo`: um código de `Tools::MotivosDoSeguroAuto::MOTIVOS`;
# - `texto`: o que o modelo deve fazer, sem nenhum valor achado pela Justos (nome, nascimento, sexo, placa);
# - `faltando`: só nomes de parâmetro da ferramenta (`data_nascimento`, `placa`);
# - `extra`: o que mais o modelo precisa para seguir, com chaves em texto (`versoes`, `motivo`). Nunca dado pessoal.
Autonomia::Agents::Tools::Native::SeguroAuto::Falta = Struct.new(:codigo, :texto, :faltando, :extra, keyword_init: true) do
  def initialize(codigo:, texto:, faltando: [], extra: {})
    super
  end
end
