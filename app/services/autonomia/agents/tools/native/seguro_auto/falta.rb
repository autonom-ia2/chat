# O QUE FALTA para cotar o Seguro Auto Justos (#3273): a resposta das peças que conferem o pedido (`VeiculoDoAuto`,
# `Segurado`, `PedidoDoAuto`) quando a cotação não pode seguir. A ferramenta transforma em recusa
# (`recusar(falta.codigo, falta.texto, faltando: falta.faltando)`) e junta `extra` ao retorno.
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
