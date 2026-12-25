# Um pedido ao Guia dentro de uma conversa (#861): a pergunta, a resposta e o
# que ele fez para chegar nela.
#
# `pedido_id` é o mesmo id do `Pedido` no Redis. A tela continua buscando a
# resposta por lá enquanto ela não chega; aqui fica o que sobra depois, para a
# tela reabrir a conversa e para o time investigar um relato (`Investigacao`).
#
# `diagnostico` é o que o Guia leu, chamou e decidiu — só metadado. Nunca entra
# instrução, catálogo, trecho da base, conteúdo do que foi lido nem valor que a
# pessoa mandou gravar (`Registro`).
#
# A exceção são os gráficos (#3158), em `diagnostico['graficos']`: o jsonb já
# existe e evita uma migration. Eles trazem só o que a resposta do turno já diz
# (nomes e números do relatório), e é daqui que voltam ao reabrir a conversa.
# Também a parte do que o Guia anotou que a resposta mostrou, em `diagnostico['anotacoes']`: só qual parte (#4082).
class Autonomia::Guide::Turno < ApplicationRecord
  include Autonomia::Guide::LugarDaAcao

  self.table_name = 'autonomia_guide_turns'

  PENDENTE = 'pending'.freeze
  PRONTO = 'done'.freeze
  FALHOU = 'failed'.freeze
  RETIDO = 'retido'.freeze
  # A pessoa escreveu enquanto o Guia trabalhava em outro pedido (`Pedido.acrescentar`). Este turno não tem resposta
  # própria: quem responde é o turno de `junto_de`.
  JUNTO = 'junto'.freeze
  STATUS = [PENDENTE, PRONTO, FALHOU, RETIDO, JUNTO].freeze

  # Os estados de uma ação sem desfazer, os mesmos da tela. `comecou` é a que ainda não tem desfecho (`AcaoConfirmada`).
  ACAO_COMECOU = 'comecou'.freeze
  ACAO_FEITA = 'feita'.freeze
  ACAO_FALHOU = 'falhou'.freeze
  # O "Não" da pessoa (#4085).
  ACAO_CANCELADA = 'cancelada'.freeze

  belongs_to :conversa, class_name: 'Autonomia::Guide::Conversa', foreign_key: :conversation_id,
                        inverse_of: :turnos, touch: true
  belongs_to :execucao, class_name: 'Autonomia::Guide::Execucao', foreign_key: :execution_id, optional: true,
                        inverse_of: false

  validates :pedido_id, presence: true, uniqueness: true
  validates :status, inclusion: { in: STATUS }

  scope :de, ->(account, user) { where(account_id: account.id, user_id: user.id) }
  # Sem os turnos das ações que esperam a vez (`FilaDeAcoes`): eles não têm pergunta nem resposta.
  scope :sem_a_fila, -> { where("autonomia_guide_turns.diagnostico ->> 'fila_de' IS NULL") }
  # Todos os da mesma pergunta: o dela e os da fila.
  scope :da_mesma_pergunta, lambda { |turno|
    where(conversation_id: turno.conversation_id)
      .where("autonomia_guide_turns.pedido_id = :pedido OR autonomia_guide_turns.diagnostico ->> 'fila_de' = :pedido", pedido: turno.da_pergunta)
  }

  # Os anexos que a tela mostrou no balão: só nome e tipo. O arquivo em si é
  # apagado em 1 dia (`LimparArquivosJob`), e o áudio da voz nunca é guardado.
  TIPOS_DE_ANEXO = %w[documento imagem].freeze
  MAX_NOME_DE_ANEXO = 255

  class << self
    # O aviso do Guia (#935) entra na conversa como um turno sem pergunta: o Guia falou primeiro.
    def do_aviso(conversa, aviso)
      create!(conversa: conversa, account_id: conversa.account_id, user_id: conversa.user_id, pedido_id: SecureRandom.uuid,
              pergunta: '', status: PRONTO, resposta: aviso.texto,
              diagnostico: { 'aviso_id' => aviso.id }.merge(::Autonomia::Guide::AcessoDoTurno.marca_do_aviso(aviso)))
    end

    def abrir(conversa:, pedido_id:, pergunta:, tela:, anexos: [])
      create!(conversa: conversa, account_id: conversa.account_id, user_id: conversa.user_id, pedido_id: pedido_id,
              pergunta: pergunta.to_s, tela: tela.to_s.presence, anexos: limpar_anexos(anexos))
    end

    # O desfecho do pedido, com o diagnóstico. Best-effort: a resposta sai pelo
    # `Pedido`, e uma falha aqui não pode segurá-la. Roda antes do `Pedido`
    # terminar: a pergunta seguinte (`ChatJob#encerrar`) já lê esta resposta no histórico.
    # -> o `acao` que ficou, que pode ter recebido as que esperavam em outra fila (`TrocaNaFila`); nil se nada foi gravado.
    #
    # Falhou no meio (banco ocupado, trava vencida)? Nada ficou pela metade, e a segunda vez costuma dar certo: a pessoa nem
    # percebe.
    def concluir(pedido_id, resultado, diagnostico)
      tentativa ||= 1
      gravar_o_desfecho(find_by(pedido_id: pedido_id), resultado.to_h.with_indifferent_access, diagnostico)
    rescue StandardError => e
      Rails.logger.warn("[autonomia][guide][turno] concluir pedido=#{pedido_id} tentativa=#{tentativa} #{e.class}")
      retry if (tentativa += 1) <= 2
    end

    # A mensagem junta que vai ser respondida por conta própria: virou a pergunta seguinte (`ChatJob#encerrar`).
    def reabrir(pedido_id)
      find_by(pedido_id: pedido_id)&.update!(status: PENDENTE, diagnostico: {})
    rescue StandardError => e
      Rails.logger.warn("[autonomia][guide][turno] reabrir pedido=#{pedido_id} #{e.class}")
    end

    def juntar(pedido_id, junto_de)
      find_by(pedido_id: pedido_id)&.update!(status: JUNTO, diagnostico: { 'junto_de' => junto_de.to_s })
    rescue StandardError => e
      Rails.logger.warn("[autonomia][guide][turno] juntar pedido=#{pedido_id} #{e.class}")
    end

    def falhou?(pedido_id) = exists?(pedido_id: pedido_id, status: FALHOU)

    # O que o Guia fez antes de cair fica no turno, como em `concluir`: a execução some em 5 dias, e a conversa não. O
    # acesso com que ele agiu também fica (`Contexto#abrir_execucao`).
    def falhar(pedido_id, diagnostico)
      turno = find_by(pedido_id: pedido_id)
      return if turno.nil?

      pelo_dado = ::Autonomia::Guide::RegistroDoPasso.fechar!(turno.execucao) ? pelo_feito(turno.execucao) : {}
      feito = turno.execucao ? { passos: turno.execucao.resumo['passos'] } : {}
      acesso = turno.diagnostico.to_h.slice(::Autonomia::Guide::AcessoDoTurno::CHAVE)
      turno.update!(status: FALHOU, diagnostico: acesso.merge(diagnostico), **feito, **pelo_dado,
                    **::Autonomia::Guide::SemConfirmar.new(turno).no_turno)
    rescue StandardError => e
      Rails.logger.warn("[autonomia][guide][turno] falhar pedido=#{pedido_id} #{e.class}")
    end

    # A pergunta não chegou à fila: ninguém trabalhou nela, e mandá-la outra vez não repete nada
    # (`PerguntaRepetida`). A falha do `ChatJob` não passa por aqui: ele pode já ter mexido na conta.
    def nao_entrou_na_fila(pedido_id, error)
      falhar(pedido_id, ::Autonomia::Guide::Registro.new.diagnostico(erro: error.class.name).merge('nao_entrou_na_fila' => true))
    end

    private

    # A execução em que nenhum passo terminou não vai para a tela, mas o turno continua ligado a ela: é onde está o que ficou
    # na dúvida (`SemConfirmar`).
    def gravar_o_desfecho(turno, dados, diagnostico)
      return if turno.nil?

      na_vez_da_pessoa(turno.user_id) do
        # Travado: a pergunta repetida pode estar levando o turno para outra conversa, e a fila vai com ele.
        turno.lock!
        dados.merge!(::Autonomia::Guide::TrocaNaFila.no_desfecho(turno, dados))
        campos = desfecho(dados).reject { |campo, valor| campo == :execution_id && valor.nil? }
        turno.update!(campos.merge(diagnostico: com_o_que_mostrou(diagnostico, dados)))
        ::Autonomia::Guide::FilaDeAcoes.guardar(turno, dados[:acao])
        turno.conversa.turnos.da_mesma_pergunta(turno).select(&:acao).each(&:lembrar_a_que_saiu)
        dados[:acao]
      end
    end

    # O banco mostrou que foi feito: a pessoa lê isso no lugar da falha.
    def pelo_feito(execucao)
      { status: PRONTO, resposta: ::Autonomia::Guide::RespostaDoFeito.new(execucao.resumo).texto }
    end

    def desfecho(resultado)
      execucao = resultado[:execucao].to_h.with_indifferent_access
      { status: status_de(resultado), resposta: resultado[:text], navegacoes: Array(resultado[:navigations]),
        artigos: Array(resultado[:artigos]), execution_id: execucao[:id],
        acao: ::Autonomia::Guide::FilaDeAcoes.sem_proximas(resultado[:acao]), passos: Array(execucao[:passos]) }
    end

    # Os gráficos e a lista do que o Guia anotou, para a conversa reaberta mostrar de novo.
    def com_o_que_mostrou(diagnostico, dados)
      mostrou = { 'graficos' => Array(dados[:graficos]).map { |grafico| grafico.to_h.deep_stringify_keys },
                  'anotacoes' => dados[:anotacoes] }.compact_blank
      mostrou.empty? ? diagnostico : diagnostico.to_h.merge(mostrou)
    end

    def status_de(resultado)
      return RETIDO if resultado[:retido]
      return FALHOU unless resultado[:available]

      PRONTO
    end

    def limpar_anexos(anexos)
      Array(anexos).first(::Autonomia::Guide::Arquivos::MAX_POR_TURNO).filter_map do |anexo|
        next unless anexo.respond_to?(:to_h) || anexo.respond_to?(:to_unsafe_h)

        dados = (anexo.respond_to?(:to_unsafe_h) ? anexo.to_unsafe_h : anexo.to_h).with_indifferent_access
        nome = dados[:nome].to_s.first(MAX_NOME_DE_ANEXO)
        next if nome.blank?

        { 'nome' => nome, 'tipo' => TIPOS_DE_ANEXO.include?(dados[:tipo].to_s) ? dados[:tipo].to_s : TIPOS_DE_ANEXO.first }
      end
    end
  end

  def pendente? = status == PENDENTE

  # O Guia já tinha respondido (ou desistido) quando o processo caiu: a resposta guardada é a que a tela recebe, sem
  # perguntar ao modelo de novo (`ChatJob`).
  def respondido? = [PRONTO, RETIDO, FALHOU].include?(status)

  def resultado
    feita = execucao_para_tela
    ::Autonomia::Guide::Chat::Result.new(
      text: resposta, navigation: navegacoes.first, navigations: navegacoes, artigo: artigos.first, artigos: artigos,
      acao: acao_com_a_fila, execucao: feita, tarefa: tarefa_para_tela, graficos: graficos,
      revisao: revisao_para_tela, anotacoes: anotacoes, available: status != FALHOU, retido: (true if status == RETIDO), escalate: false,
      do_servidor: diagnostico.to_h.values_at('erro', 'falha').any?(&:present?)
    )
  end

  # A ação deste turno com as que esperam a vez depois dela.
  def acao_com_a_fila
    return if acao.nil?

    acao_para_tela(::Autonomia::Guide::FilaDeAcoes.new(conversa.turnos.da_mesma_pergunta(self).order(:created_at, :id).to_a).proximas(self))
  end

  # A ida e a volta deste turno, no formato do histórico do Guia. O aviso (#935) não tem pergunta, e o
  # Guia lê o número dele para achar o sinal em `autonomia/avisos`.
  def mensagens
    return [{ role: 'assistant', content: "#{resposta}\n(aviso #{aviso_id})" }] if aviso_id

    [{ role: 'user', content: pergunta }, ({ role: 'assistant', content: resposta } if resposta.present?)].compact
  end

  # O pedido da pergunta em que esta ação foi proposta, quando ela não foi a primeira (`FilaDeAcoes`).
  def fila_de
    diagnostico.is_a?(Hash) ? diagnostico[::Autonomia::Guide::FilaDeAcoes::CHAVE] : nil
  end

  # O pedido da pergunta que propôs a ação deste turno.
  def da_pergunta = fila_de || pedido_id

  # Sem toque da pessoa, ou sem desfecho conhecido.
  def acao_aberta? = [nil, ACAO_COMECOU].include?(acao_estado)

  # O pedido que leu esta mensagem e respondeu por ela (status `junto`).
  def junto_de
    diagnostico.is_a?(Hash) ? diagnostico['junto_de'] : nil
  end

  def nao_entrou_na_fila?
    status == FALHOU && diagnostico.is_a?(Hash) && diagnostico['nao_entrou_na_fila'] == true
  end

  # O Guia fora do ar (`Chat#unavailable`) termina como falha; o registro diz qual foi. A tela reabre a conversa com
  # a mesma frase que mostrou na hora.
  def fora_do_ar?
    status == FALHOU && diagnostico.is_a?(Hash) && diagnostico['erro'] == 'indisponivel'
  end

  def aviso_id
    diagnostico.is_a?(Hash) ? diagnostico['aviso_id'] : nil
  end

  # `proximas`: as ações que esperam a vez depois desta (`FilaDeAcoes#proximas`).
  def para_tela(proximas: [])
    { 'pedido_id' => pedido_id, 'pergunta' => pergunta, 'anexos' => anexos, 'status' => status,
      'resposta' => resposta, 'navegacoes' => navegacoes, 'artigos' => artigos, 'acao' => acao_para_tela(proximas),
      'acao_estado' => acao_estado, 'acao_resultado' => acao_resultado, 'execucao' => execucao_para_tela,
      'aviso_id' => aviso_id, 'tarefa' => tarefa_para_tela, 'junto_de' => junto_de, 'fora_do_ar' => fora_do_ar?,
      'graficos' => graficos, 'revisao' => revisao_para_tela, 'anotacoes' => anotacoes, 'criado_em' => created_at.iso8601 }
  end

  def acao_para_tela(proximas)
    return acao.merge(mudou_de_conversa) if acao_estado == ACAO_CANCELADA && corrigida?

    proximas.empty? ? acao : acao.merge('fila' => acao['fila'].to_h.merge('proximas' => proximas))
  end

  # #3158 — os gráficos do turno, para o painel redesenhar ao reabrir a conversa. -> Array ou nil.
  def graficos = mostrado('graficos')

  # #4082 — a parte do que o Guia anotou que esta resposta mostra. A tela busca a lista de agora.
  def anotacoes = mostrado('anotacoes')

  def mostrado(chave) = diagnostico.is_a?(Hash) ? diagnostico[chave].presence : nil

  # #936 — a tarefa longa planejada neste turno: o cartão volta ao reabrir a conversa e busca o
  # andamento em `GET tarefas/:id`.
  def tarefa_para_tela
    tarefa = ::Autonomia::Guide::Tarefa.where(turno_id: id).order(:id).last
    tarefa && { 'id' => tarefa.id, 'status' => tarefa.status }
  end

  # #3158 (B8b) — a revisão de conversas começada neste turno: o cartão volta ao reabrir a conversa e acompanha
  # em `GET guide/revisoes/:id`.
  def revisao_para_tela
    revisao = ::Autonomia::Guide::Revisao.where(turno_id: id).order(:id).last
    revisao && { 'id' => revisao.id, 'status' => revisao.status }
  end

  # O desfazer vale 5 dias; a conversa fica guardada sem prazo. Enquanto a
  # execução existe, a tela recebe o resumo ao vivo (com o botão de desfazer).
  # Depois, só o que foi feito.
  def execucao_para_tela
    return execucao.resumo_do_feito if execucao.present?
    return nil if passos.blank?

    { 'passos' => passos, 'vencida' => true }
  end
end
