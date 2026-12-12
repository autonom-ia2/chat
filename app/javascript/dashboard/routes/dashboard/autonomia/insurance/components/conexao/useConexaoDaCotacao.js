import { computed, onScopeDispose, ref } from 'vue';
import { createSharedComposable } from '@vueuse/core';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import {
  CONNECTION_STATES,
  buildConnection,
  isTransientState,
} from '../../insuranceContract';

// #3703 PR 1 — a conexão da corretora com o Aggilizador, lida uma vez e dividida entre o topo da página (TopoDaConexao)
// e o corpo da aba (CorpoDaConexao), que ficam em lugares diferentes: o topo vem antes das abas. Lê também o Agente de
// Cotação (GET /quote_agent), porque o topo fala do objetivo: o agente cotando para o cliente, não só a conexão.
//
// `tela` diz o que a aba mostra. A CAUSA DECIDE ANTES DO STATUS (achado do Codex r3): `failure.cause` chega com
// `actor: broker` tanto para senha recusada quanto para vagas ocupadas, e cada uma tem a sua tela. Neste PR, qualquer
// conexão com falha registrada cai em `antiga`; as telas de cada causa chegam nos PRs 2 a 5 da #3703.
//   carregando — ainda lendo;
//   nao_abriu  — a leitura da conexão não voltou: a tela não sabe o estado e não oferece conectar por engano;
//   primeira   — nunca conectou, e quem está aqui pode conectar (com o cofre de senhas ligado);
//   conectando — conectando agora (preparando, entrando, lendo os produtos pela primeira vez);
//   pronta     — pronta e sem falha, com ou sem alerta nos produtos (seguradora recusou, produto sem seguradora, nenhum
//                produto: PR 4); inclui "lendo os produtos de novo" (`conferindo`);
//   antiga     — os demais (senha, vagas, Aggilizador fora, quem só vê sem conexão, sem cofre). A aba antiga os mostra
//                dentro da moldura nova até o PR de cada um.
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
    // Quem não aceitou o acesso da corretora, pelo código (para juntar com a cotação) e pelo nome, que é o que diz em
    // qual cadastro ela precisa entrar.
    recusadas: seguradoras
      .filter(
        seg =>
          (seg?.integration_status ?? seg?.integrationStatus) ===
          'auth_required'
      )
      .map(seg => ({
        codigo: String(seg?.code || seg?.name || ''),
        nome: seg?.name || seg?.code || '',
      }))
      .filter(seg => seg.codigo),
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
  const erroAoConectar = ref(false);
  const conferirFalhou = ref(false);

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
      acompanhar();
      return true;
    } catch (e) {
      erroAoConectar.value = true;
      // A resposta pode ter se perdido depois de o servidor guardar o acesso: a tela relê o estado, e se a conexão
      // já começou, ela segue para as etapas sozinha.
      try {
        const { data } = await AutonomiaInsuranceAPI.getConnection();
        aplicar(data.payload);
        if (isTransientState(conexao.value.status)) acompanhar();
        else lerAgente();
      } catch (erro) {
        // fica o aviso, com o que foi digitado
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

  // Lendo os produtos de novo ("Conferir agora"): a conexão já foi lida uma vez e continua valendo.
  const conferindo = computed(
    () =>
      status.value === CONNECTION_STATES.DISCOVERING &&
      Boolean(conexao.value.last_capability_scan_at)
  );

  const podeConectarAqui = podeGerenciar =>
    podeGerenciar && conexao.value.encryption_available === true;

  const telaPara = podeGerenciar => {
    if (carregando.value) return 'carregando';
    if (falhou.value) return 'nao_abriu';
    if (temFalha.value) return 'antiga';
    if (status.value === CONNECTION_STATES.NOT_CONFIGURED) {
      return podeConectarAqui(podeGerenciar) ? 'primeira' : 'antiga';
    }
    if (conferindo.value) return 'pronta';
    if (isTransientState(status.value)) return 'conectando';
    if (status.value === CONNECTION_STATES.READY) return 'pronta';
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

  // #3703 PR 4 — os alertas da conexão pronta. Corretora de verdade quase sempre tem alguma seguradora recusando: a
  // conexão continua pronta, a tela nova mostra o alerta e o que fazer, e o agente segue cotando com as outras.
  // Com o agente lido, só importa o que ele cota; sem ele, tudo o que a corretora tem.
  const temAgente = computed(() =>
    ['cotando', 'sem_canal', 'pausado', 'sem_produto'].includes(
      situacaoDoAgente.value
    )
  );
  const importa = produto => !temAgente.value || agenteCota(produto);
  // Quem recusou, juntando a cotação (`insurers_pending_auth`) e a leitura dos produtos, POR CÓDIGO: a mesma
  // seguradora pode vir com nomes um pouco diferentes das duas fontes. Registro antigo da cotação não tem `by_code`, e os
  // nomes dele não dizem de que código são: entram na lista de nomes, sem contar duas vezes.
  const recusadas = computed(() => {
    const p = conexao.value.insurers_pending_auth;
    const porCodigo =
      p?.by_code && typeof p.by_code === 'object' ? p.by_code : null;
    const mapa = new Map();
    (Array.isArray(p?.codes) ? p.codes : []).forEach(codigo =>
      mapa.set(String(codigo), porCodigo?.[codigo] || '')
    );
    produtos.value.filter(importa).forEach(produto =>
      produto.recusadas.forEach(({ codigo, nome }) => {
        if (!mapa.get(codigo)) mapa.set(codigo, nome);
      })
    );
    const nomes = [...mapa.values()].filter(Boolean);
    if (!porCodigo && Array.isArray(p?.names)) {
      p.names.filter(Boolean).forEach(nome => {
        if (!nomes.includes(nome)) nomes.push(nome);
      });
    }
    const n = Math.max(mapa.size, nomes.length);
    return n ? { n, nomes, em: p?.codes?.length ? p.observed_at : null } : null;
  });
  const semSeguradora = produto => produto.cotam === 0;
  const comAlerta = computed(
    () =>
      Boolean(recusadas.value) ||
      produtos.value.some(p => importa(p) && semSeguradora(p))
  );
  const semProduto = computed(() => produtos.value.length === 0);
  // Sem produto porque a lista nunca foi lida (o healthcheck lê depois): a tela não afirma que nada está liberado.
  const produtosLidos = computed(() =>
    Boolean(conexao.value.last_capability_scan_at)
  );

  return {
    conexao,
    carregando,
    falhou,
    falhas,
    agente,
    agenteFalhou,
    enviando,
    erroAoConectar,
    conferirFalhou,
    status,
    produtos,
    produtosDoAgente,
    agenteCota,
    conferindo,
    situacaoDoAgente,
    temAgente,
    importa,
    recusadas,
    semSeguradora,
    comAlerta,
    semProduto,
    produtosLidos,
    telaPara,
    carregar,
    conectar,
    conferirAgora,
    trocar,
    retomar,
  };
}

export const useConexaoDaCotacao = createSharedComposable(useConexao);
