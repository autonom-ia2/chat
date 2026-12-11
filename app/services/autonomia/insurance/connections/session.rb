# A SESSÃO COMPARTILHADA da conexão com o portal.
#
# CORREÇÃO DE 11/09/2026 — este cabeçalho dizia "o AGGER aceita uma sessão viva por login: abrir
# outra invalida a anterior". É FALSO, e foi medido duas vezes contra o portal real:
#   - 05/09: sete logins EM SEQUÊNCIA devolveram o MESMO id de sessão, e o token do primeiro
#     continuou respondendo 200 depois de todos os outros. Virou canário vivo em
#     `autonomia-adapters/test/contract/agger.sessao-unica.live.test.ts`;
#   - 10/09, agora sob CORRIDA: seis logins SIMULTÂNEOS coexistiram (um id de sessão para os seis,
#     zero precisaram derrubar a anterior), e doze sessões da mesma conta fizeram 1.202 chamadas
#     autenticadas em 30 s sem uma falha, com mediana de latência IGUAL à de seis sessões — não há
#     disputa (`autonomia-adapters/scripts/discovery/provar-sessoes-paralelas.ts`).
#
# A frase antiga importa porque é ela que faria o próximo engenheiro serializar cotação por
# corretora — e essa fila nos tornaria o gargalo que o portal não é. Uma corretora tem vários
# clientes cotando ao mesmo tempo; cotar em paralelo é requisito de produto, não conveniência.
#
# ENTÃO POR QUE A SESSÃO CONTINUA MORANDO NA CONEXÃO (conta + provider), e não em quem chama? Por
# economia e clareza, não por exclusividade:
#   - o portal avisa "já existe uma sessão ativa" em TODO login e devolve a MESMA sessão. Abrir uma
#     por chamador seria pagar um login de até 60 s (`Http::READ_TIMEOUT`) dezenas de vezes por
#     cotação para receber de volta o que já tínhamos;
#   - uma cotação consulta o resultado de poucos em poucos segundos por até 7 minutos, e o
#     healthcheck varre todas as conexões de 30 em 30 minutos: sem compartilhar, cada passada dessas
#     seria um login;
#   - guardar a sessão em UM lugar é o que faz `session_expires_at` significar alguma coisa.
#
# CONCORRÊNCIA: o caminho feliz não pega trava (a sessão viva é lida direto). Só quem precisa ABRIR
# pega a trava do login e RECHECA lá dentro — duas cotações que começam juntas fazem um login só, e a
# segunda encontra a sessão que a primeira acabou de gravar. Isso é economia de login, e NÃO
# serialização de cotação: quem já tem sessão viva não passa por trava nenhuma.
#
# A TRAVA DO LOGIN MORA NO REDIS, NÃO NA LINHA (auditoria da conexão, 05/11/2026, achado 11). Era um
# `with_lock` em volta do login, e o login leva até 60 s (`Http::READ_TIMEOUT`). Quem esperava a linha
# caía no `statement_timeout` de 14 s com `QueryCanceled`, e a cotação gastava uma tentativa. Agora quem
# não pegou a trava não segura conexão de banco: olha a linha de meio em meio segundo até a sessão do
# outro aparecer, ou até a trava ser solta e ele mesmo poder abrir.
class Autonomia::Insurance::Connections::Session
  # Maior que a seção crítica inteira: login de até 65 s no conector (abrir + ler), mais a gravação da
  # sessão, que pode esperar a linha até o `statement_timeout` de 14 s. A trava vence sozinha se o
  # processo que a pegou morrer, mas nunca no meio de um login vivo — se vencesse, o `unlock` de quem a
  # pegou apagaria a trava do seguinte.
  TRAVA_DO_LOGIN = 95.seconds
  ESPERA_ENTRE_OLHADAS = 0.5
  # Quanto tempo a recusa de um login fica visível para quem estava esperando por ele.
  RECUSA_VISIVEL = 30.seconds

  # `espera:` é o máximo que este chamador aguarda o login de OUTRO processo. Job aguarda a trava inteira;
  # requisição web passa menos (o Rack::Timeout corta em 15 s).
  def initialize(connection, connector: ::Autonomia::Insurance::Connector.client, espera: TRAVA_DO_LOGIN)
    @connection = connection
    @connector = connector
    @espera = espera
    @reusada = false
  end

  # A sessão entregue ao bloco do último `with_fresh_session` já estava gravada (e não acabou de nascer)?
  # O Sync usa para não renovar uma sessão recém-aberta quando o portal a recusa no payload.
  def sessao_reusada?
    @reusada
  end

  # -> Hash da sessão. Levanta Connector::Error quando não dá para abrir (o chamador traduz em
  # status da conexão, como o Sync já faz).
  def resolve!
    return @connection.session if @connection.session_live?

    open_under_lock!
    session = @connection.session
    raise ::Autonomia::Insurance::Connector::Error.new(:auth_required, 'session unavailable') if session.blank?

    session
  end

  # O portal recusou o que guardamos — a sessão acabou antes do prazo que gravamos. Esquece e abre
  # outra. -> Hash da nova sessão.
  #
  # (Correção de 11/09/2026: aqui se lia também "ou substituída por um login feito fora daqui".
  # Medido e falso: login da mesma conta não substitui nem invalida a sessão anterior.)
  #
  # `recusada` é a sessão que o portal recusou. Só ELA é esquecida, e dentro da trava da linha: entre a
  # recusa e aqui, outro processo pode ter aberto uma sessão nova, e apagá-la custaria mais um login
  # (achado 12). A trava da linha aqui é curta — não há chamada ao portal dentro dela.
  def renew!(recusada = @connection.session)
    @connection.with_lock do
      @connection.forget_session! if @connection.session == recusada
    end
    resolve!
  end

  # Roda o bloco com a sessão da conexão e, se o PORTAL recusar essa sessão, esquece, abre outra e
  # tenta UMA vez. -> o que o bloco devolver.
  #
  # `session_live?` só sabe do PRAZO QUE NÓS GRAVAMOS, e prazo gravado não é prova: a sessão pode ter
  # morrido antes dele (o portal encurtar a validade, a limpeza noturna — janelas longas nunca foram
  # observadas, e a medição de 10/09 durou minutos). Quando isso acontece, a linha fica com uma
  # sessão que PARECE viva e toda chamada morre em 403 até o prazo vencer.
  #
  # (Correção de 11/09/2026: aqui se lia "alguém entrou no portal pelo navegador e derrubou a nossa —
  # o AGGER aceita uma sessão por login". Medido e falso: logins da mesma conta compartilham a
  # sessão, e nenhum token anterior foi invalidado. A causa PROVADA do incidente de 05/09 também era
  # outra, e já está corrigida — o handler redigia o token e mandava a palavra `<REDACTED>` como
  # `Authorization`. O motivo honesto é o do parágrafo acima, e ele basta para a renovação existir.)
  #
  # UMA tentativa, não um laço: se o login novo também for recusado, o problema é a credencial, e
  # insistir só multiplica login no portal.
  #
  # SÓ RENOVA SESSÃO REUSADA (achado 5). Antes, a renovação valia sempre que houvesse sessão gravada —
  # inclusive uma já vencida, que não foi usada: o `resolve!` fazia o login, o portal recusava, e o
  # `renew!` fazia OUTRO login igual. Agora o erro do próprio login sobe direto, e uma sessão que acabou
  # de nascer também não é renovada (o portal devolveria a mesma, porque compartilha a sessão da conta).
  def with_fresh_session
    @reusada = @connection.session_live?
    session = resolve!
    begin
      yield session
    rescue ::Autonomia::Insurance::Connector::Error => e
      raise unless e.kind == :auth_required && @reusada

      yield renew!(session)
    end
  end

  # A SESSÃO QUE JÁ ESTÁ VIVA, e nenhuma outra — para quem roda DENTRO DO TURNO, com o modelo
  # esperando (a consulta de placa da conferência e a ferramenta `consultar_placa`, entrega 2).
  # Abrir sessão é login no portal com o teto de 60 s do conector (`Http::READ_TIMEOUT`), e o turno
  # não pode esperar isso: `bound_async_spec` guarda que "a 60s call cannot hold the turn". Sem
  # sessão viva o bloco não roda e o retorno é nil; se o portal recusar a que parecia viva, o erro
  # sobe SEM renovação — quem abre e renova é o healthcheck e o job do envio, fora do turno.
  def with_live_session
    return nil unless @connection.session_live?

    yield @connection.session
  end

  private

  # O RECHECK dentro da trava é o que faz duas chamadas concorrentes gerarem UM login: a segunda
  # espera, encontra a sessão que a primeira acabou de gravar, e não abre outra.
  #
  # Quem espera desiste depois de `@espera` (no máximo o tempo em que a trava do outro vence sozinha).
  #
  # RECUSA RECENTE VALE PARA TODOS. Se um login desta conexão foi recusado nos últimos `RECUSA_VISIVEL`
  # ("Sessões lotadas", portal fora), quem chega relança o mesmo erro em vez de tentar o seu: cada um que
  # tentasse seria mais um login recusado em sequência, justamente o que o recuo do healthcheck existe
  # para evitar. A checagem vem antes da trava e de novo dentro dela, porque a recusa pode ter sido
  # gravada entre uma e outra.
  #
  # A espera esgotada leva a causa `:espera_do_login`: não é notícia do portal, e o Sync não apaga o
  # diagnóstico por ela.
  def open_under_lock!
    inicio = Time.current
    loop do
      return if @connection.reload.session_live?

      relancar_recusa_recente!
      return abrir_com_trava! if trava.lock(chave_da_trava, TRAVA_DO_LOGIN.to_i)

      if Time.current > inicio + @espera
        raise ::Autonomia::Insurance::Connector::Error.new(:timeout, 'session opening elsewhere did not finish', {},
                                                           causa: :espera_do_login)
      end

      sleep(ESPERA_ENTRE_OLHADAS)
    end
  end

  def abrir_com_trava!
    return if @connection.reload.session_live?

    relancar_recusa_recente!
    abrir_registrando_recusa!
  ensure
    trava.unlock(chave_da_trava)
  end

  # Só a recusa do NOSSO login é gravada. A relançada acima não regrava: regravar renovaria o prazo da
  # chave a cada chamador, e a recusa nunca venceria.
  def abrir_registrando_recusa!
    open!
  rescue ::Autonomia::Insurance::Connector::Error => e
    registrar_recusa!(e)
    raise
  end

  # Só o `kind` e a mensagem do conector (já sem credencial) e os `details` da falha classificada.
  def registrar_recusa!(erro)
    ::Redis::Alfred.set(chave_da_recusa, { kind: erro.kind, message: erro.message, details: erro.details.to_h,
                                           credencial: impressao_da_credencial, at: Time.current.iso8601 }.to_json,
                        ex: RECUSA_VISIVEL.to_i)
  end

  # A recusa vale para a MESMA credencial. O corretor que erra a senha e corrige em seguida precisa ter a
  # senha nova testada, não receber a recusa da antiga. A impressão sai do texto CIFRADO (nunca da senha):
  # credencial salva de novo é cifrada de novo e muda a impressão.
  def impressao_da_credencial
    cifrado = "#{@connection.ciphertext_for(:username)}|#{@connection.ciphertext_for(:password)}"
    Digest::SHA256.hexdigest(cifrado).first(16)
  end

  # A chave vence sozinha em `RECUSA_VISIVEL`; existir é ser recente.
  def relancar_recusa_recente!
    bruto = ::Redis::Alfred.get(chave_da_recusa)
    return if bruto.blank?

    recusa = JSON.parse(bruto)
    return unless recusa['credencial'] == impressao_da_credencial

    raise ::Autonomia::Insurance::Connector::Error.new(recusa['kind'].to_sym, recusa['message'], recusa['details'].to_h,
                                                       causa: :recusa_recente)
  end

  def chave_da_recusa
    "autonomia:insurance:connection:#{@connection.id}:login_recusado"
  end

  def trava
    @trava ||= ::Redis::LockManager.new
  end

  def chave_da_trava
    "autonomia:insurance:connection:#{@connection.id}:login"
  end

  def open!
    raise ::Autonomia::Insurance::Connector::Error.new(:validation, 'credentials missing') unless @connection.credentials_present?

    payload = @connector.open_session(provider: @connection.provider, username: @connection.username,
                                      password: @connection.password)
    unless payload.is_a?(Hash) && payload['data'].is_a?(Hash)
      raise ::Autonomia::Insurance::Connector::Error.new(:protocol, 'session payload is not a hash')
    end

    @connection.store_session!(payload['data'], expires_at: payload['expires_at'],
                                                account_label: payload['account_label'].to_s.truncate(120).presence)
    esquecer_aviso_de_conta_em_uso!
  end

  # O AVISO DE "CONTA EM USO" QUE MENTIA — o que sobrou do critério 1.5.
  #
  # O portal devolve "Já existe uma sessão ativa com esse usuário" no MESMO 201 do login
  # bem-sucedido, em TODO login: 6 de 6 nos logins simultâneos de 10/09/2026, e também nos sete
  # logins em sequência de 05/09. É aviso de REUSO da sessão que ele compartilha, não notícia de que
  # outra pessoa esteja na conta. Nós gravávamos isso em `account_already_active` e a tela de
  # Conexões AFIRMAVA ao corretor que a conta estava sendo usada em outro lugar — depois do primeiro
  # login da conta, para sempre, e quase sempre a "outra pessoa" era a nossa própria sessão anterior
  # (healthcheck de 30 em 30 minutos, polling de cotação de poucos em poucos segundos).
  #
  # NADA NO PAYLOAD DISCRIMINA, e é por isso que o aviso morre em vez de ser refinado:
  #   - `already_active` é a presença do texto na mensagem, e a mensagem vem sempre;
  #   - `session_started_at` é o `createdAt` da sessão COMPARTILHADA — foi o mesmo valor para os seis
  #     logins simultâneos. Diz quando a sessão começou, nunca quem a abriu;
  #   - comparar esse instante com o nosso último login foi CONSIDERADO E DESCARTADO, e o motivo não
  #     é falta do dado: o instante fica dentro do blob OPACO da sessão (`openSession` devolve o
  #     `AggerSession` inteiro em `data`, e `session_payload` guarda o blob como veio). Usá-lo
  #     exigiria interpretar o blob — contra o contrato, que diz que só o adapter sabe o que tem lá
  #     dentro — e ainda assumir que `createdAt` só muda quando a sessão do portal expira, e
  #     expiração nunca foi observada. Sem essa segunda suposição a comparação seria a mesma
  #     afirmação de antes, agora com aritmética por cima.
  # Alarme que não discrimina é alarme falso, e alarme falso permanente treina o corretor a ignorar
  # a tela inteira.
  #
  # Aqui só se APAGA o que uma versão anterior gravou. Não é limpeza cosmética: enquanto a chave
  # existir no banco, ela é uma afirmação falsa esperando o próximo leitor.
  def esquecer_aviso_de_conta_em_uso!
    @connection.forget_metadata!('account_already_active')
  end
end
