# O que a leitura anota no material sobre o que ficou de fora dele, incluído em Autonomia::Agents::Source (quem lê
# Source::PAGINAS_DE_FORA continua lendo dali).
module Autonomia::Agents::Source::AnotacoesDaLeitura
  # #1426 — as páginas do PDF que ficaram de fora da leitura (teto, página grande, prazo), para o aviso ao dono.
  PAGINAS_DE_FORA = 'paginas_de_fora'.freeze
  # #3540 — o arquivo que traz o resto de outro lido em parte ("Mandar o resto em outro arquivo"): o id daquele.
  CONTINUA_DE = 'continua_de'.freeze
  # #3540 — a pessoa contou na conversa o que ficou de fora deste material ("Já contei o que falta"): quando.
  RESTO_CONTADO = 'resto_contado'.freeze

  # #3540 — esperando vaga para ler o arquivo (Knowledge::LeituraPesada): a tela segue em "Lendo…".
  def anotar_na_fila!
    anotar!(Autonomia::Agents::Source::PROGRESSO, { 'na_fila' => true }, status: :processing, sync_token: sync_token)
  end

  # #3540 — "Já contei o que falta" (Material::Resolver): o cartão do que ficou de fora sai, e o material fica com o lido.
  def anotar_resto_contado!
    anotar!(RESTO_CONTADO, Time.current.iso8601, status: :ready)
  end
end
