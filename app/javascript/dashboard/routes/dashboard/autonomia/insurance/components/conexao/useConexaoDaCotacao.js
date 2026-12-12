import { computed, onScopeDispose, ref, watch } from 'vue';
import { createSharedComposable, useNow } from '@vueuse/core';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import {
  CONNECTION_STATES,
  FAILURE_CAUSES,
  buildConnection,
  isTransientState,
} from '../../insuranceContract';
import { usuarioCurto } from './usuarioCurto';
import { telaDaFalha } from './telaDaFalha';

// #3703 PR 1 — a conexão da corretora com o Aggilizador, lida uma vez e dividida entre o topo da página (TopoDaConexao)
// e o corpo da aba (CorpoDaConexao), que ficam em lugares diferentes: o topo vem antes das abas. Lê também o Agente de
// Cotação (GET /quote_agent), porque o topo fala do objetivo: o agente cotando para o cliente, não só a conexão.
//
// `tela` diz o que a aba mostra. A CAUSA DECIDE ANTES DO STATUS (achado do Codex r3): `failure.cause` chega com
// `actor: broker` tanto para senha recusada quanto para vagas ocupadas, e cada uma tem a sua tela. As falhas, quem só vê
// e a conta sem cofre saem de `telaDaFalha` (PR 3 e 5), com a lista das telas lá.
//   carregando — ainda lendo;
//   nao_abriu  — a leitura da conexão não voltou: a tela não sabe o estado e não oferece conectar por engano;
//   primeira   — nunca conectou, e quem está aqui pode conectar (com o cofre de senhas ligado);
//   conectando — conectando agora (preparando, entrando, lendo os produtos pela primeira vez);
//   pronta     — pronta, sem falha e sem alerta nos produtos; inclui "lendo os produtos de novo" (`conferindo`);
//   antiga     — só os alertas nos produtos (seguradora recusou, produto sem seguradora, sem produto), que são do
//                PR 4. Quando ele entrar, esta saída deixa de existir.
//
// `agente` diz em que pé está o Agente de Cotação, para o topo da conexão pronta:
//   desconhecido — a leitura do agente não voltou (a tela fala só da conexão);
//   sem_agente | sem_canal | pausado | sem_produto | cotando.

// Mesma cadência da aba de hoje: de 3 em 3 s enquanto conecta. Passadas 20 consultas, a tela não desiste (o esboço
// pede acompanhar até um estado final): passa a olhar de 15 em 15 s, até a conexão assentar ou a pessoa sair da aba.
const INTERVALO_MS = 3000;
const INTERVALO_LONGO_MS = 15000;
const CONSULTAS_RAPIDAS = 20;

// O produto e as seguradoras dele, do jeito que a tela lê. `capabilities` é gravado cru pelo adapter (ver o comentário
// longo em InsuranceConnectionsTab): produto sem `insurers` não pode derrubar a tela, e `enabled` é quem decide se cota.
const normalizarProduto = item => {
  const seguradoras = Array.isArray(item?.insurers) ? item.insurers : [];
  return {
    product: String(item?.product ?? ''),
    label: item?.label || '',
    seguradoras: seguradoras.length,
    cotam: seguradoras.filter(seg => seg?.enabled === true).length,
    recusaram: seguradoras.filter(
      seg =>
        (seg?.integration_status ?? seg?.integrationStatus) === 'auth_required'
    ).length,
  };
};

function useConexao() {
  const conexao = ref(buildConnection());
  const carregando = ref(true);
  const falhou = ref(false);
  // Quantas vezes seguidas a leitura falhou: na segunda, a tela oferece o suporte.
  const falhas = ref(0);
  // O agente: `undefined` enquanto não leu ou quando a leitura falhou; `null` quando não existe.
  const agente = ref(undefined);
  const agenteFalhou = ref(false);
  // Conectar e "Conferir agora": o pedido em andamento e o que não deu certo nele.
  const enviando = ref(false);
  // #3703 PR 3 e 5 — "Já liberei, tentar agora" e "Desconectar" em voo: um de cada vez, e a releitura das telas de
  // espera não aplica um estado velho por cima da resposta deles.
  const ocupado = ref(false);
  const erroAoConectar = ref(false);
  const conferirFalhou = ref(false);
  // #3703 PR 2 — a troca da senha nesta visita: em andamento, recusada pelo Aggilizador ou aceita. A contagem que
  // sobrevive a recarregar a página é a do servidor (`recusas_seguidas`); esta só cobre a visita.
  const trocandoSenha = ref(false);
  // Quantas senhas o Aggilizador recusou nesta visita (a da chegada não conta).
  const recusadasNaVisita = ref(0);
  const senhaAceita = ref(false);
  // A troca começou numa conexão que nunca leu os produtos: o caminho é o da primeira vez (as etapas, a tela pronta).
  const trocaNaPrimeira = ref(false);
  const erroAoTrocar = ref(false);
  // O usuário que a pessoa digitou nesta visita e o servidor recebeu. Não é segredo (ela acabou de escrever): a tela o
  // mostra por extenso para ela conferir, e o mascarado do servidor fica para quem chega de outra visita.
  const usuarioDigitado = ref('');
  const guardarUsuario = username => {
    if (username) usuarioDigitado.value = username;
  };
  // O envio com usuário novo não voltou: não dá para saber qual usuário o servidor guardou. A tela volta ao mascarado
  // do servidor, que reflete o que ficou lá, em vez de mostrar um usuário de antes (achado do Codex).
  const esquecerUsuario = username => {
    if (username) usuarioDigitado.value = '';
  };
  const usuarioMostrado = computed(
    () => usuarioDigitado.value || usuarioCurto(conexao.value.username_hint)
  );

  let acompanhamento = null;
  // Cada parada muda a geração: uma consulta que já estava em voo quando a pessoa saiu da aba (ou quando outro
  // acompanhamento começou) volta e não agenda mais nada.
  let geracao = 0;
  const pararAcompanhamento = () => {
    geracao += 1;
    if (acompanhamento) clearTimeout(acompanhamento);
    acompanhamento = null;
  };
  // A pessoa saiu da aba: nenhum pedido que ainda volte depois disso agenda outra consulta.
  let descartado = false;
  onScopeDispose(() => {
    descartado = true;
    pararAcompanhamento();
  });

  const aplicar = payload => {
    conexao.value = { ...buildConnection(), ...(payload || {}) };
  };

  const lerAgente = async () => {
    agenteFalhou.value = false;
    try {
      const { data } = await AutonomiaInsuranceAPI.getQuoteAgent();
      agente.value = data.payload ?? null;
    } catch (e) {
      agente.value = undefined;
      agenteFalhou.value = true;
    }
  };

  // Acompanha até assentar. Falha de rede numa consulta não para o acompanhamento: a próxima tenta de novo.
  const acompanhar = (consulta = 0) => {
    pararAcompanhamento();
    if (descartado || !isTransientState(conexao.value.status)) return;
    const minha = geracao;
    const espera =
      consulta < CONSULTAS_RAPIDAS ? INTERVALO_MS : INTERVALO_LONGO_MS;
    acompanhamento = setTimeout(async () => {
      try {
        const { data } = await AutonomiaInsuranceAPI.getConnection();
        if (minha !== geracao) return;
        aplicar(data.payload);
        // Assentou: os produtos que o agente cota dependem dos produtos lidos agora (o servidor só mostra a ele o
        // ramo que a conexão tem), então o agente é lido de novo.
        if (!isTransientState(conexao.value.status)) lerAgente();
      } catch (e) {
        // segue olhando
      }
      if (minha === geracao) acompanhar(consulta + 1);
    }, espera);
  };

  // #3703 PR 3 — as telas de falha que esperam o servidor (a conexão volta sozinha, a equipe conserta, quem cuida
  // troca a senha) releem a conexão de tempos em tempos: quando ela volta, a tela muda sozinha. Sem resposta, fica a
  // tela de antes, e a próxima volta tenta de novo.
  const reler = async () => {
    if (enviando.value || ocupado.value || trocandoSenha.value) return;
    const minha = geracao;
    try {
      const { data } = await AutonomiaInsuranceAPI.getConnection();
      if (minha !== geracao || enviando.value || ocupado.value) return;
      // eslint-disable-next-line no-use-before-define
      trocar(data.payload);
      // eslint-disable-next-line no-use-before-define
      retomar();
    } catch (e) {
      // fica a tela de antes
    }
  };

  // O agente não segura a tela: se ele não vier, a tela fala só da conexão.
  const carregar = async () => {
    pararAcompanhamento();
    carregando.value = true;
    falhou.value = false;
    try {
      const [{ data }] = await Promise.all([
        AutonomiaInsuranceAPI.getConnection(),
        lerAgente(),
      ]);
      aplicar(data.payload);
      falhas.value = 0;
      acompanhar();
    } catch (e) {
      falhou.value = true;
      falhas.value += 1;
    } finally {
      carregando.value = false;
    }
  };

  // A senha sai daqui uma vez só, no POST, e nunca volta do servidor. Quem chama limpa o campo quando der certo.
  const conectar = async ({ username, password }) => {
    enviando.value = true;
    erroAoConectar.value = false;
    try {
      const { data } = await AutonomiaInsuranceAPI.connect({
        username,
        password,
      });
      aplicar(data.payload);
      guardarUsuario(username);
      acompanhar();
      return true;
    } catch (e) {
      erroAoConectar.value = true;
      esquecerUsuario(username);
      // A resposta pode ter se perdido depois de o servidor guardar o acesso: a tela relê o estado, e se a conexão
      // já começou, ela segue para as etapas sozinha.
      try {
        const { data } = await AutonomiaInsuranceAPI.getConnection();
        aplicar(data.payload);
        // O servidor recebeu: a senha não fica no campo para reaparecer se o Aggilizador recusar.
        if (isTransientState(conexao.value.status)) {
          erroAoConectar.value = false;
          guardarUsuario(username);
          acompanhar();
          return true;
        }
        lerAgente();
      } catch (erro) {
        // fica o aviso, com o que foi digitado
      }
      return false;
    } finally {
      enviando.value = false;
    }
  };

  // Senha nova numa conexão que já existe: o mesmo POST, só com a senha (o servidor guarda o usuário que já tinha) ou
  // com o usuário novo. O resultado chega pela própria resposta ou pelo acompanhamento, e o `watch` abaixo decide se a
  // senha foi aceita ou recusada.
  const trocarSenha = async ({ username, password }) => {
    enviando.value = true;
    erroAoTrocar.value = false;
    trocaNaPrimeira.value = !conexao.value.last_capability_scan_at;
    trocandoSenha.value = true;
    senhaAceita.value = false;
    try {
      const { data } = await AutonomiaInsuranceAPI.connect({
        username,
        password,
      });
      aplicar(data.payload);
      guardarUsuario(username);
      acompanhar();
      return true;
    } catch (e) {
      // Como no `conectar`: a resposta pode ter se perdido com a senha já guardada. Relida antes de voltar a acompanhar
      // a troca, para o estado de antes (a recusa antiga) não contar como recusa desta senha.
      trocandoSenha.value = false;
      erroAoTrocar.value = true;
      esquecerUsuario(username);
      try {
        const { data } = await AutonomiaInsuranceAPI.getConnection();
        aplicar(data.payload);
        if (isTransientState(conexao.value.status)) {
          trocandoSenha.value = true;
          erroAoTrocar.value = false;
          guardarUsuario(username);
          acompanhar();
          return true;
        }
      } catch (erro) {
        // fica o aviso, com a senha no campo
      }
      return false;
    } finally {
      enviando.value = false;
    }
  };

  const conferirAgora = async () => {
    enviando.value = true;
    conferirFalhou.value = false;
    try {
      const { data } = await AutonomiaInsuranceAPI.rescan();
      aplicar(data.payload);
      acompanhar();
    } catch (e) {
      conferirFalhou.value = true;
    } finally {
      enviando.value = false;
    }
  };

  // A aba antiga (telas que este PR ainda não desenhou) mexeu na conexão: a moldura nova passa a ler o mesmo estado,
  // e a tela troca sozinha quando o problema se resolve lá. Enquanto ela está na tela, o acompanhamento é dela (o
  // polling de sempre); quando a tela nova volta, quem acompanha é esta (`retomar`, no corpo).
  const trocar = payload => {
    if (!payload) return;
    pararAcompanhamento();
    aplicar(payload);
  };
  // Se ela já voltou assentada, o agente é lido de novo (o que ele cota depende dos produtos lidos).
  const retomar = () => {
    if (isTransientState(conexao.value.status)) acompanhar();
    else lerAgente();
  };

  const status = computed(() => conexao.value.status);
  const falha = computed(() => conexao.value.failure ?? null);
  const temFalha = computed(() => Boolean(falha.value?.cause));

  // O Aggilizador recusou a senha da corretora. Só esta causa leva às telas de senha: `actor: broker` também chega
  // para as vagas ocupadas, que não são senha (achado do Codex r3).
  const senhaRecusada = computed(
    () =>
      falha.value?.cause === FAILURE_CAUSES.CREDENTIAL_REJECTED &&
      !isTransientState(status.value)
  );
  // Do servidor (#3738); até ele entrar, 0 e nada, e a conta é a da visita: a recusa que trouxe a pessoa até aqui
  // mais as desta visita.
  const recusas = computed(() =>
    Math.max(
      Number(conexao.value.recusas_seguidas) || 0,
      1 + recusadasNaVisita.value
    )
  );
  const foraDesde = computed(() => conexao.value.fora_desde || null);
  // Decisão 10: na 3ª recusa seguida a tela para de oferecer a tentativa, para não bloquear o acesso da corretora.
  const nivelDaSenha = computed(() => {
    if (recusas.value >= 3) return 'terceira';
    if (recusas.value >= 2) return 'de_novo';
    return 'mudou';
  });
  // A conexão nunca leu os produtos: tudo é "primeira vez" (o formulário com usuário e senha), nunca "parou de cotar".
  const nuncaLida = computed(() => !conexao.value.last_capability_scan_at);

  // A troca da senha assentou: recusada (a tela pede de novo) ou aceita (o aviso verde, até sair da aba).
  watch(conexao, agora => {
    if (!trocandoSenha.value || isTransientState(agora.status)) return;
    trocandoSenha.value = false;
    if (agora.failure?.cause === FAILURE_CAUSES.CREDENTIAL_REJECTED) {
      recusadasNaVisita.value += 1;
      return;
    }
    // Aceita: a conta das recusas recomeça.
    recusadasNaVisita.value = 0;
    if (agora.status === CONNECTION_STATES.READY && !trocaNaPrimeira.value) {
      senhaAceita.value = true;
    }
  });

  // Os produtos liberados no Aggilizador. O que não está liberado não ajuda ninguém na tela.
  const produtos = computed(() =>
    (conexao.value.capabilities?.products ?? [])
      .filter(item => item?.enabled)
      .map(normalizarProduto)
  );

  // Os ramos que o agente cota (`specialists[].ramo`, do GET /quote_agent). Vazio sem agente.
  const ramosDoAgente = computed(
    () =>
      new Set(
        (agente.value?.specialists ?? []).map(s => s?.ramo).filter(Boolean)
      )
  );
  const agenteCota = produto => ramosDoAgente.value.has(produto.product);
  // Os produtos que o agente cota, entre os que a corretora tem no Aggilizador.
  const produtosDoAgente = computed(() => produtos.value.filter(agenteCota));

  // Pronta de verdade: sem falha registrada, sem seguradora recusando e com seguradora em todo produto. Qualquer
  // alerta nos produtos é tela do PR 4 (seguradora recusou, produto sem seguradora, sem produto).
  const semAlerta = computed(
    () =>
      !temFalha.value &&
      !conexao.value.insurers_pending_auth?.codes?.length &&
      produtos.value.length > 0 &&
      produtos.value.every(p => p.cotam > 0 && p.recusaram === 0)
  );

  // Lendo os produtos de novo ("Conferir agora"): a conexão já foi lida uma vez e continua valendo.
  const conferindo = computed(
    () =>
      status.value === CONNECTION_STATES.DISCOVERING &&
      Boolean(conexao.value.last_capability_scan_at)
  );

  // Os prazos das falhas (pedir ajuda depois de 2 horas, a sessão que caiu há mais de 90 minutos) mudam a tela sozinhos.
  const agora = useNow({ interval: 60000 });

  const podeConectarAqui = podeGerenciar =>
    podeGerenciar && conexao.value.encryption_available === true;

  const telaPara = podeGerenciar => {
    if (carregando.value) return 'carregando';
    if (falhou.value) return 'nao_abriu';
    // Conferindo a senha que a pessoa acabou de mandar. Vem antes da causa: enquanto confere, o servidor mantém a
    // recusa antiga em `failure` (os estados de passagem não tocam no diagnóstico), e ela não é desta senha.
    if (trocandoSenha.value && isTransientState(status.value)) {
      return trocaNaPrimeira.value ? 'conectando' : 'conferindo_senha';
    }
    if (senhaRecusada.value && podeConectarAqui(podeGerenciar)) {
      return nuncaLida.value ? 'senha_primeira' : 'senha_recusada';
    }
    // #3703 PR 3 e 5 — as falhas, quem só vê e a conta sem cofre (telaDaFalha.js). Nenhuma cai na aba antiga.
    const daFalha = telaDaFalha({
      conexao: conexao.value,
      podeGerenciar,
      podeConectar: podeConectarAqui(podeGerenciar),
      agora: agora.value.getTime(),
    });
    if (daFalha) return daFalha;
    if (status.value === CONNECTION_STATES.NOT_CONFIGURED) return 'primeira';
    if (conferindo.value) return semAlerta.value ? 'pronta' : 'antiga';
    if (isTransientState(status.value)) return 'conectando';
    if (status.value === CONNECTION_STATES.READY && semAlerta.value) {
      return 'pronta';
    }
    return 'antiga';
  };

  // O Agente de Cotação, na ordem do esboço: o agente nasce parado e sem canal, e o passo dele é escolher o canal.
  const situacaoDoAgente = computed(() => {
    if (agente.value === undefined) return 'desconhecido';
    if (agente.value === null) return 'sem_agente';
    if (!agente.value.tem_onde_trabalhar) return 'sem_canal';
    if (!agente.value.enabled || agente.value.status !== 'active') {
      return 'pausado';
    }
    return produtosDoAgente.value.length ? 'cotando' : 'sem_produto';
  });

  return {
    conexao,
    carregando,
    falhou,
    falhas,
    agente,
    agenteFalhou,
    enviando,
    ocupado,
    erroAoConectar,
    conferirFalhou,
    erroAoTrocar,
    usuarioDigitado,
    usuarioMostrado,
    recusadasNaVisita,
    senhaAceita,
    nivelDaSenha,
    recusas,
    foraDesde,
    status,
    produtos,
    produtosDoAgente,
    agenteCota,
    conferindo,
    situacaoDoAgente,
    telaPara,
    agora,
    carregar,
    reler,
    conectar,
    trocarSenha,
    conferirAgora,
    trocar,
    retomar,
  };
}

export const useConexaoDaCotacao = createSharedComposable(useConexao);
