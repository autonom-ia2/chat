# Cuidar dos comentários (#4059): quantas páginas de comentários a Fonte lê. A fila só fala dos comentários de até 7 dias, e a Meta os entrega
# do mais novo para o mais velho, POR_PAGINA de cada vez (os mesmos do cartão de Seus posts). Com uma página só, quem comentou antes dos 50
# mais novos não aparecia, e a tela dizia "Ninguém precisa de você agora".
#
# A leitura vai para a página seguinte até uma página INTEIRA passar de 7 dias (um comentário antigo no meio não a para: a ordem é a que a
# Meta promete, não a que conferimos) e só com dois tetos: PAGINAS e o tempo. O tempo é um só para a leitura inteira, inclusive no anúncio
# nas duas redes, porque ela roda dentro da requisição da tela, que o Rack::Timeout corta em 15 s.
#
# As linhas de todas as páginas são juntadas como a Meta as mandou, antes de virarem fios: no Instagram, a cópia da resposta da conta que
# traz o `from` pode estar noutra página (Crm::MetaAds::InstagramCommentThreads).
#
# `incompleta`: nil, 'limit' (há mais comentários do que as PAGINAS) ou 'failed' (a Meta falhou numa página ou o tempo acabou). Fica o que
# já foi lido, sem erro: quem mostra a lista só não pode dizer que não há mais ninguém.
class Crm::MetaAds::ComentariosIa::LeituraEmPaginas
  POR_PAGINA = Meta::AdsGraphClient::SeusPosts::COMENTARIOS_POR_POST
  PAGINAS = 10
  # Das páginas além da primeira, somadas.
  SEGUNDOS = 8
  # Da leitura inteira: com a primeira página lenta, as outras têm menos.
  SEGUNDOS_AO_TODO = 11
  NO_JOB = 60
  LIMITE = 'limit'.freeze
  FALHOU = 'failed'.freeze

  attr_reader :incompleta, :por_pagina

  # As telas de comentários: a primeira página delas, e "Ver mais" busca a seguinte.
  def self.da_tela
    new(paginas: 1, por_pagina: Instagram::CommentsClient::PAGE_LIMIT)
  end

  # O que a prévia, o ensaio e o resumo leem: exemplos e a primeira conta, não a fila.
  def self.uma_pagina
    new(paginas: 1)
  end

  # Fora da requisição (LerAntigosJob).
  def self.no_job
    new(segundos: NO_JOB, ao_todo: NO_JOB)
  end

  # Sem a hora, não se sabe: não conta como antiga.
  def self.antiga?(linha)
    hora = Time.zone.parse((linha['timestamp'] || linha['created_time']).to_s)
    hora.present? && hora < Crm::MetaAds::ComentariosIa::Cuidar::JANELA.ago
  end

  def initialize(paginas: PAGINAS, segundos: SEGUNDOS, ao_todo: SEGUNDOS_AO_TODO, por_pagina: POR_PAGINA)
    @paginas = paginas
    @por_pagina = por_pagina
    @segundos = segundos
    @fim = agora + ao_todo
  end

  # primeira: { 'data' =>, 'paging' => } da primeira página. Todas as linhas lidas.
  def do_instagram(canal, media_id, primeira)
    juntar(primeira) do |cursor|
      Instagram::CommentsClient.new(canal, timeout: [resta, Instagram::CommentsClient::TIMEOUT_SECONDS].min)
                               .comments(media_id, after: cursor, limit: por_pagina)
    end
  end

  # cliente: o da Página, com Meta::AdsGraphClient::PageComments.
  def da_pagina(cliente, post_id, primeira)
    juntar(primeira) { |cursor| cliente.com_prazo(@prazo).more_post_comments(post_id, cursor, limit: por_pagina) }
  end

  private

  def juntar(pagina, &)
    linhas = Array(pagina['data'])
    lidas = 1
    while (cursor = proxima(pagina))
      return parar(LIMITE, linhas) if lidas >= @paginas

      resultado = ler(cursor, &)
      return parar(FALHOU, linhas) unless resultado&.ok

      pagina = resultado.data.to_h
      linhas += Array(pagina['data'])
      lidas += 1
    end
    unicas(linhas)
  end

  def ler(cursor)
    @prazo ||= [agora + @segundos, @fim].min
    yield(cursor) if resta.positive?
  end

  # O cursor da página seguinte, ou nil quando ela não importa mais.
  def proxima(pagina)
    return if toda_antiga?(Array(pagina['data'])) || pagina.dig('paging', 'next').blank?

    pagina.dig('paging', 'cursors', 'after').presence
  end

  def toda_antiga?(linhas)
    linhas.any? && linhas.all? { |linha| self.class.antiga?(linha) }
  end

  def parar(motivo, linhas)
    @incompleta = motivo unless @incompleta == FALHOU
    unicas(linhas)
  end

  # Chegou comentário novo entre uma página e outra: o último pode vir de novo.
  def unicas(linhas)
    linhas.uniq { |linha| linha['id'].to_s }
  end

  def resta
    @prazo - agora
  end

  def agora
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
