# A agente do GPT-Live esperando o backend das ferramentas (#3759, a ligação 6 da porta oficial). No Live, quem chama a
# ferramenta é um backend (Voz::SessaoLive::APOIO): a agente delega, diz "vou ver aqui" e espera a resposta dele, que
# pede as ferramentas ou responde. Antes, a Ponte não sabia dessa espera: na ligação 6 o backend nunca respondeu, a linha
# ficou 15 s calada, o vigia do silêncio perguntou "você ainda está aí?" e a agente inventou que "a seguradora ainda está
# respondendo". Aqui:
#
# 1. Da delegação até o backend responder, a espera entra no vigia da espera da ferramenta (EsperaDaFerramenta), com as
#    mesmas falas: a linha nunca fica mais de ~6 s calada, e o silêncio da linha não conta como cliente calado. Quando o
#    backend pede ferramentas, a espera passa a ser a delas; devolvidas as saídas, o backend segue e a espera volta.
# 2. O backend falhou (`response.failed`, ou a configuração recusada) ou não respondeu até o PRAZO: a agente recebe
#    NAO_RESPONDEU, diz a verdade ao cliente e promete por escrito. O que ficou sem fazer vai ao registro da ligação
#    (NAO_FEITA), e o turno de depois (Voz::DepoisDaLigacao) faz por escrito, com as ferramentas do texto.
module Waha::Ligacoes::Ia::EsperaDoApoio
  # Em provas (12/12/2026, a delegação inteira da agente contratada), o backend respondeu em 1 a 2,5 s.
  PRAZO = 20
  # O que ficou sem fazer na ligação, no formato dos resultados tardios (EsperaDaFerramenta::TARDIOS).
  NAO_FEITA = { 'ferramenta' => 'consulta_da_ligacao', 'estado' => 'nao_feita' }.freeze
  NAO_RESPONDEU = 'Não deu para ver isso agora. Não diga nenhum resultado e não diga que ainda está esperando alguém. ' \
                  'Diga ao cliente, numa frase, que vai mandar isso por escrito aqui no WhatsApp logo depois da ligação, e ' \
                  "pergunte se pode ajudar em mais alguma coisa. #{Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas::SEM_JARGAO}".freeze

  # A espera do backend, com o que o vigia da espera usa de uma ferramenta pendente.
  Espera = Struct.new(:desde, :janela, :janela_avisada, :lembretes, keyword_init: true) do
    def self.comecar(desde)
      new(desde: desde, janela: Waha::Ligacoes::Ia::EsperaDaFerramenta::JANELA, janela_avisada: false, lembretes: 0)
    end

    def falas = Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas
  end

  private

  # A agente delegou. Só o GPT-Live delega: no motor que chama a ferramenta direto, nada aqui acontece.
  def delegou
    @espera_do_apoio ||= Espera.comecar(relogio)
    @com_apoio = true
  end

  # Devolvidas as saídas das ferramentas, o backend segue (EventosDaVoz#seguir_o_apoio).
  def voltar_ao_apoio
    delegou if @com_apoio
  end

  def apoio_voltou
    @espera_do_apoio = nil
  end

  def apoio_falhou
    Rails.logger.warn("[voz] backend das ferramentas falhou call=#{@call_id}")
    desistir_do_apoio
  end

  def desistir_do_apoio
    @espera_do_apoio = nil
    @apoio_nao_feito = true
    @ultima_atividade = relogio
    para_a_voz { |voz| voz.orientar(NAO_RESPONDEU) }
  end

  def esperas = @espera_do_apoio ? [*super, @espera_do_apoio] : super

  def lembrar_a_espera
    if @espera_do_apoio && relogio - @espera_do_apoio.desde > PRAZO
      Rails.logger.warn("[voz] backend das ferramentas sem resposta call=#{@call_id} prazo=#{PRAZO}")
      desistir_do_apoio
    end
    super
  end

  # No fim da ligação: o backend que falhou, ou que ainda não tinha respondido.
  def tardios_do_apoio = @apoio_nao_feito || @espera_do_apoio ? [NAO_FEITA] : []
end
