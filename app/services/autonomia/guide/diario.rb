# O caderno em que o Guia anota o que mudou no banco enquanto age (#855).
#
# O Guia executa pelos mesmos endpoints da tela, e cada endpoint grava do seu
# jeito. Por isso o "antes" não pode sair de uma lista de recursos escrita à
# mão: sai do próprio Rails. Toda linha que um model cria, altera ou apaga
# durante a ação passa pelos callbacks de `Autonomia::Guide::Anotavel`, e este
# caderno guarda o estado dela como o Postgres o tem (row_to_json). Assim o
# desfazer vale para as 487 ações do catálogo, inclusive as que ainda não
# existem.
#
# O caderno só existe dentro de `gravando`, na thread que executa a ação. Fora
# dele, os callbacks não fazem nada além de olhar uma variável da thread.
#
# O que ele NÃO enxerga, ele diz: apagar sem callback (`delete_all`, SQL
# direto) não passa pelo model, então não há "antes" para pôr de volta. Essas
# tabelas viram `pendencias` na execução, e a tela avisa que aquela parte não
# volta. As exceções que ele aprendeu a ver (#4085): o que o Rails solta ou
# apaga por SQL junto com um registro (`Pendurados`), a gravação direta que
# avisa (`anotando`), as etiquetas e os arquivos (`config/initializers/autonomia_guide_diario.rb`).
module Autonomia::Guide::Diario
  CHAVE = :autonomia_guide_diario

  # O próprio caderno e a trilha de auditoria não entram nele. Nem a conversa
  # com o Guia e o registro do pedido (#861): são do Guia, não dado da conta, e o
  # desfazer não pode apagá-los. Eles são gravados fora do caderno (`ChatJob`);
  # isto é a rede para quem um dia gravar lá dentro. A memória (#933) também:
  # quem a desfaz é a pessoa, no painel. A tarefa longa (#936) e os itens dela também: são o
  # controle da máquina, e o desfazer de um lote não pode voltar o contador dela.
  FORA = %w[autonomia_guide_executions autonomia_guide_changes audits
            autonomia_guide_conversations autonomia_guide_turns autonomia_guide_memorias
            autonomia_guide_tasks autonomia_guide_task_items].freeze

  APAGAR = 'DELETE'.freeze

  # Jobs que apagam ou alteram dado DEPOIS da requisição, fora do caderno. Se um
  # passo deixou um deles na fila, parte do que ele fez não volta com o desfazer.
  # As ações conhecidas por isso já pedem confirmação (`Acoes::SEM_DESFAZER`);
  # esta é a rede para o caso que ninguém previu. O que tira a etiqueta apagada de quem a usava não entra: ela volta com
  # todos (`EtiquetaApagada`).
  JOBS_QUE_APAGAM = %w[
    ActiveRecord::DestroyAssociationAsyncJob DeleteObjectJob
    Companies::DeleteJob MacrosExecutionJob BulkActionsJob
  ].freeze
  EVENTOS_DE_JOB = %w[enqueue.active_job enqueue_at.active_job].freeze

  Entrada = Struct.new(:objeto, :tabela, :record_type, :record_id, :operacao, :antes, :depois, keyword_init: true)

  class Sessao
    # `jobs` (#936): TODO job que o passo deixou na fila, por classe — a pausa de segurança de uma
    # tarefa longa mostra quantos. Os que apagam continuam virando pendência.
    # `ao_criar`: roda na mesma transação que grava cada registro novo (`RegistroDoPasso`).
    attr_reader :entradas, :apagadas_por_sql, :jobs, :ao_criar

    def initialize(ao_criar: nil)
      @ao_criar = ao_criar
      @entradas = []
      @antes = {}.compare_by_identity
      @apagadas_por_sql = Hash.new(0)
      @sem_filhos = Hash.new(0)
      @jobs_que_apagam = []
      @nao_voltam = []
      @jobs = Hash.new(0)
    end

    # Tabela que perdeu mais linhas do que o caderno guarda.
    def nao_volta(tabela) = @nao_voltam << tabela

    # O DELETE dos filhos roda mesmo sem filho nenhum: não é parte que deixa de voltar.
    def sem_filhos(tabela) = @sem_filhos[tabela] += 1

    def guardar_antes(objeto, linha)
      @antes[objeto] = linha
    end

    def antes_de(objeto)
      @antes.delete(objeto) || {}
    end

    def anotar(entrada)
      @entradas << entrada
    end

    def job_enfileirado(job)
      nome = job.class.name
      @jobs[nome] += 1
      @jobs_que_apagam << nome if JOBS_QUE_APAGAM.include?(nome)
    end

    def sql_executado(sql)
      texto = sql.to_s.lstrip
      return unless texto[0, APAGAR.size].upcase == APAGAR

      tabela = texto.split[2].to_s.delete('"')
      @apagadas_por_sql[tabela] += 1 unless FORA.include?(tabela)
    end

    # Tabelas em que o banco apagou mais linhas do que os models anotaram.
    def pendencias
      anotadas = @entradas.select { |entrada| entrada.operacao == 'destroy' }.map(&:tabela).tally
      tabelas = @apagadas_por_sql.filter_map { |tabela, total| tabela if total > anotadas.fetch(tabela, 0) + @sem_filhos[tabela] }
      (tabelas + @nao_voltam + @jobs_que_apagam).uniq
    end
  end

  module_function

  def sessao
    Thread.current[CHAVE]
  end

  def ativo?
    sessao.present?
  end

  # Executa o bloco anotando tudo, e grava as mudanças como o passo `passo` da
  # execução. Devolve o que o bloco devolveu.
  #
  # `ao_persistir` (#936) recebe o que o bloco devolveu e roda na MESMA transação que grava as
  # mudanças: o item de uma tarefa longa fica `feito` junto com o que dá para desfazer dele, nunca
  # um sem o outro. O bloco em si fica fora de transação, de propósito: o que a plataforma enfileira
  # ao confirmar (`after_commit`) tem de acontecer aqui dentro, onde o caderno ouve.
  #
  # `com_volta: false` (#4085): a ação sai da plataforma ou termina num job (`Acoes::SEM_DESFAZER`). O que ela mudou não é
  # guardado: desfazer só a parte daqui apagaria a mensagem que o cliente já recebeu.
  def gravando(execucao, passo, ao_persistir: nil, com_volta: true)
    raise ArgumentError, 'o caderno do Guia já está aberto nesta thread' if ativo?

    atual = Sessao.new(ao_criar: ->(criado) { ::Autonomia::Guide::RegistroDoPasso.nasceu(execucao, passo, criado) })
    Thread.current[CHAVE] = atual
    ouvintes = ouvir(atual)

    resultado = yield
    Thread.current[CHAVE] = nil
    ActiveRecord::Base.transaction do
      persistir(execucao, passo, atual) if com_volta
      ao_persistir&.call(resultado)
    end
    resultado
  ensure
    Array(ouvintes).each { |ouvinte| ActiveSupport::Notifications.unsubscribe(ouvinte) }
    Thread.current[CHAVE] = nil
  end

  # O SQL e os jobs DESTA thread, durante a ação. As notificações são globais;
  # a conferência da sessão deixa de fora o que outras threads fazem ao mesmo tempo.
  def ouvir(atual)
    sql = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
      atual.sql_executado(payload[:sql]) if Thread.current[CHAVE].equal?(atual)
    end
    jobs = EVENTOS_DE_JOB.map do |evento|
      ActiveSupport::Notifications.subscribe(evento) do |*, payload|
        atual.job_enfileirado(payload[:job]) if Thread.current[CHAVE].equal?(atual)
      end
    end
    [sql, *jobs]
  end

  # Só vira mudança o que de fato ficou no banco (`Conferencia`), conferido aqui, na hora, quando ninguém mais mexeu
  # naquelas linhas.
  def persistir(execucao, passo, atual)
    base = execucao.mudancas.maximum(:ordem).to_i
    linhas = Conferencia.new(atual.entradas).mudancas.each_with_index.map do |entrada, indice|
      { execution_id: execucao.id, passo: passo, ordem: base + indice + 1, tabela: entrada.tabela,
        record_type: entrada.record_type, record_id: entrada.record_id, operacao: entrada.operacao,
        antes: entrada.antes, depois: entrada.depois, created_at: Time.current, updated_at: Time.current }
    end
    # Em lote e sem callback: a mudança é registro do caderno, não dado da conta.
    ::Autonomia::Guide::Mudanca.insert_all!(linhas) if linhas.any? # rubocop:disable Rails/SkipsModelValidations
    execucao.anotar_pendencias(atual.pendencias)
    execucao.anotar_jobs(atual.jobs)
  end

  # A mesma trava do UPDATE: segura quem vai alterar a linha, e não quem só cria algo ligado a ela.
  TRAVA = 'FOR NO KEY UPDATE'.freeze
  # A do DELETE, tomada antes de ler os filhos: um que chegasse entre a leitura e o DELETE sumiria sem ser anotado (#4165).
  TRAVA_DE_APAGAR = 'FOR UPDATE'.freeze

  # A linha como o Postgres a tem, ou só as colunas pedidas. Campo cifrado volta
  # cifrado: nada passa pelo tipo do Rails.
  def linha(objeto, colunas = nil, trava: nil)
    classe = objeto.class
    conexao = classe.connection
    sql = "SELECT row_to_json(t) FROM #{conexao.quote_table_name(classe.table_name)} t " \
          "WHERE #{conexao.quote_column_name(classe.primary_key)} = #{conexao.quote(objeto.id)}#{" #{trava}" if trava}"
    dados = JSON.parse(conexao.select_value(sql) || '{}')
    colunas ? dados.slice(*colunas) : dados
  end

  def registravel?(objeto)
    ativo? && registravel_da?(objeto.class)
  end

  def registravel_da?(classe)
    classe.primary_key.is_a?(String) && FORA.exclude?(classe.table_name)
  end

  # A gravação que pula os callbacks de propósito (`update_all`, `update_columns`) e quer voltar no desfazer: quem grava
  # envolve a escrita aqui. Fora de uma ação do Guia, só roda o bloco. A linha fica travada entre as duas leituras: o que
  # outra pessoa gravar nesse instante não entra como mudança do Guia.
  def anotando(objeto)
    return yield unless registravel?(objeto)

    objeto.class.transaction do
      antes = linha(objeto, trava: TRAVA)
      yield.tap { anotar_diferenca(objeto, antes) }
    end
  end

  def anotar_diferenca(objeto, antes)
    agora = linha(objeto)
    colunas = agora.keys.reject { |coluna| agora[coluna] == antes[coluna] }
    anotar(objeto, 'update', antes: antes.slice(*colunas), depois: agora.slice(*colunas)) if colunas.any?
  end

  def antes_de_alterar(objeto)
    sessao.guardar_antes(objeto, linha(objeto, trava: TRAVA)) if registravel?(objeto)
  end

  def depois_de_alterar(objeto)
    return unless registravel?(objeto)

    antes = sessao.antes_de(objeto)
    # Só coluna de verdade: a lista de etiquetas aparece nas mudanças do model, mas mora em outra tabela.
    colunas = objeto.saved_changes.keys & objeto.class.column_names
    return if colunas.empty?

    anotar(objeto, 'update', antes: antes.slice(*colunas), depois: linha(objeto, colunas))
  end

  def depois_de_criar(objeto)
    return unless registravel?(objeto)

    anotar(objeto, 'create', depois: linha(objeto))
    sessao.ao_criar&.call(objeto)
  end

  # Os filhos entram antes do pai: o desfazer anda de trás para frente e recria o pai primeiro.
  def antes_de_apagar(objeto)
    return unless registravel?(objeto)

    sessao.guardar_antes(objeto, linha(objeto, trava: TRAVA_DE_APAGAR).merge(::Autonomia::Guide::EtiquetaApagada.em_uso(objeto)))
    Pendurados.new(objeto, sessao).anotar
  end

  def depois_de_apagar(objeto)
    anotar(objeto, 'destroy', antes: sessao.antes_de(objeto)) if registravel?(objeto)
  end

  def anotar(objeto, operacao, antes: {}, depois: {})
    sessao.anotar(Entrada.new(objeto: objeto, tabela: objeto.class.table_name, record_type: objeto.class.name,
                              record_id: objeto.id, operacao: operacao, antes: antes, depois: depois))
  end
end
