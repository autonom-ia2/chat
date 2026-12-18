# O QUE O AGENTE JÁ DISSE DESTE CASO (#3991, PR 3): o modelo só vê a foto no turno em que ela chega (o histórico é só texto). Na
# chamada seguinte, o número da apólice que ele leu na foto já não está com ele, e a nota saía sem ele (teste com IA, 18/12/2026).
# Aqui cada chamada soma às anteriores da mesma conversa e do mesmo caso: as listas juntam o que veio, sem repetir; num campo de um
# valor só, o valor novo não vazio vence. Cifrado, como a leitura do edital: a descrição de uma foto pode trazer dado pessoal.
#
# Cache fora do ar: o `redis_cache_store` devolve nil na leitura e false na escrita, sem levantar, e o caso segue com o que veio na
# chamada.
module Autonomia::Agents::Tools::Native::SeguroGarantia::CasoGuardado
  Guardado = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Guardado

  # Sete dias: o cliente que manda a apólice dias depois, quando acha, ainda cai no mesmo caso; depois disso é outro pedido.
  PRAZO = 7.days
  LISTAS = %w[documentos_vistos numeros nao_tem coberturas_exigidas].freeze
  # Vale só para a chamada em que veio.
  DESTA_CHAMADA = %w[entregar_agora].freeze

  module_function

  # -> os dados desta chamada somados aos das anteriores.
  def juntar(conversa, dados)
    juntos = somar(Guardado.abrir(Rails.cache.read(chave(conversa, dados['caso']))).to_h, dados.except(*DESTA_CHAMADA))
    Rails.cache.write(chave(conversa, dados['caso']), Guardado.cifrar(juntos), expires_in: PRAZO)
    juntos.merge(dados.slice(*DESTA_CHAMADA))
  end

  def somar(antes, agora)
    antes.merge(agora) do |campo, anterior, novo|
      LISTAS.include?(campo) ? (Array(anterior) + Array(novo)).uniq : (novo.presence || anterior)
    end
  end

  def chave(conversa, caso)
    "autonomia:garantia:caso:v1:#{conversa.account_id}:#{conversa.id}:#{caso}"
  end
end
