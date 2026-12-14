import { ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import AutonomiaAgentsAPI from 'dashboard/api/autonomia/agents';
import { generateMutationTypes } from 'dashboard/store/storeFactory';
import { destinoDaChave } from 'dashboard/components-next/conversa-canal/ligacao/ligacao';

// #3530 — as ligações de voz do agente: a linha e a gaveta "Ligações" da página do agente.
//   ler:    agente.ligacoes = { regra, canal: { id, nome, recebe_ligacao, whatsapp, oficial, teto_de_toques, pausado,
//           coexistencia, sem_porta, com_horario },
//           chave_propria, voz, parada, sotaques, pronta, porta_oficial, porta_fora } (`pronta`: false enquanto a instrução do
//           contratado não cabe na ligação, #3642, e `falta` diz por quê: 'corretora' ou 'preparo', #3845; `porta_oficial`: a conta atende ligações da API oficial, e `oficial`,
//           a caixa é dessas, #3759;
//           `parada`: 'sem_credito' ou 'chave_invalida' quando a OpenAI recusou a última ligação;
//           `sotaques`: os sotaques para escolher, só com o GPT-Live, #3662)
//           (só vem com a flag `agente_de_voz`; `regra` é nil enquanto o agente nunca ativou ligações)
//   salvar: PATCH do agente com { config: { calls: regra } }; o servidor mescla com o resto do config e confere a regra
//           (Autonomia::Agents::LigacoesDoAgente).

// Os mesmos limites do servidor: toques de 5 s, de 2 a 8 (teto de 40 s).
export const SEGUNDOS_POR_TOQUE = 5;
export const MIN_TOQUES = 2;
export const MAX_TOQUES = 8;
export const MAX_SAUDACAO = 300;

// O que vem marcado da primeira vez ("Ativar ligações"), igual ao padrão do servidor.
export const REGRA_PADRAO = Object.freeze({
  inbound: true,
  answer: Object.freeze({
    business_hours: 'after_rings',
    outside: 'now',
    rings: 4,
  }),
  outbound: false,
  // #3606 C1: depois da ligação, mandar no WhatsApp o combinado (opção do dono, desligada por padrão).
  escreve_depois: false,
  greeting: '',
  // #3662: o sotaque da voz (só no GPT-Live). `escolhido` só existe depois que a pessoa escolhe um sotaque.
  sotaque: Object.freeze({ modo: 'padrao' }),
});

export const lerLigacoes = agente => agente?.ligacoes || null;

// A OpenAI recusou a chave da conta na última ligação: a agente está ligada, mas parada (mensagens e ligações).
export const PARADAS = ['sem_credito', 'chave_invalida'];
// A parada da página inteira (o topo e a faixa), ou null.
export const paradaDaAgente = ligacoes =>
  ligacoes?.chave_propria && PARADAS.includes(ligacoes.parada)
    ? ligacoes.parada
    : null;

// A regra para a gaveta: a gravada, ou o padrão da primeira vez.
export const regraParaEditar = ligacoes => {
  const regra = ligacoes?.regra;
  return {
    ...REGRA_PADRAO,
    ...(regra || {}),
    answer: { ...REGRA_PADRAO.answer, ...(regra?.answer || {}) },
    sotaque: { ...REGRA_PADRAO.sotaque, ...(regra?.sotaque || {}) },
  };
};

// Regra que nunca atende: "Não atende" no horário e fora dele (ou só no horário, na caixa sem horário da equipe).
const nuncaAtende = ligacoes => {
  const { answer } = regraParaEditar(ligacoes);
  if (answer.business_hours !== 'never') return false;
  return !ligacoes.canal?.com_horario || answer.outside === 'never';
};

// O estado da linha, na ordem em que a pessoa precisa resolver: sem canal, canal sem ligação, nunca ativou, desligou
// o atender, o agente desligado no topo da página (`atende: false`), falta a chave da conta, a OpenAI recusou a chave
// (sem crédito ou chave que não vale mais), a voz do contratado ainda em preparo (`pronta: false`, #3642: só a
// plataforma resolve, e ele começa a atender sozinho), a porta oficial fora do ar na caixa da API oficial (#3759: as
// ligações tocam para a equipe e voltam sozinhas para o agente), tudo certo.
export const estadoDasLigacoes = ligacoes => {
  if (!ligacoes) return null;
  if (!ligacoes.canal) return 'sem_canal';
  if (!ligacoes.canal.recebe_ligacao) return 'canal_sem_ligacao';
  if (!ligacoes.regra) return 'desligado';
  if (!ligacoes.regra.inbound || nuncaAtende(ligacoes)) return 'nao_atende';
  if (ligacoes.atende === false) return 'agente_desligado';
  if (!ligacoes.chave_propria) return 'sem_chave';
  if (PARADAS.includes(ligacoes.parada)) return ligacoes.parada;
  if (ligacoes.pronta === false) return 'preparando';
  if (ligacoes.porta_fora && ligacoes.canal.oficial) return 'porta_fora';
  return 'ligado';
};

// #3759: na caixa da API oficial, a agente atende no máximo aos 15 s (`canal.teto_de_toques`), ou a Meta derruba a
// ligação. A gaveta não deixa passar disso, e a linha não promete mais.
export const maxDeToques = ligacoes =>
  ligacoes?.canal?.teto_de_toques || MAX_TOQUES;

// A frase da regra na linha, como a pessoa a escolheu na gaveta. Caixa sem horário da equipe: uma regra só, que vale a
// qualquer hora.
export const fraseDaRegra = (t, ns, ligacoes) => {
  const { answer } = regraParaEditar(ligacoes);
  const quando = answer.business_hours.toUpperCase();
  const valores = { toques: Math.min(answer.rings, maxDeToques(ligacoes)) };
  if (!ligacoes.canal?.com_horario) {
    return t(`${ns}.REGRA.SEM_HORARIO_${quando}`, valores);
  }
  return [
    t(`${ns}.REGRA.${quando}`, valores),
    t(`${ns}.REGRA.FORA_${answer.outside.toUpperCase()}`),
  ].join(' ');
};

export const toquesValidos = (toques, max = MAX_TOQUES) =>
  Math.min(max, Math.max(MIN_TOQUES, Number(toques) || MIN_TOQUES));

const { UPSERT } = generateMutationTypes('AutonomiaAgents');

// Salva pelo servidor e põe o agente devolvido na lista do painel (a página relê dele). O erro sobe para quem chama.
// Como o useSalvarAtendimento, chama a API direto para manter o status da recusa.
export function useSalvarLigacoes() {
  const store = useStore();
  const salvando = ref(false);

  const salvar = async (agente, regra) => {
    salvando.value = true;
    try {
      const { data } = await AutonomiaAgentsAPI.update(agente.id, {
        config: { calls: regra },
      });
      store.commit(`autonomiaAgents/${UPSERT}`, data);
      return data;
    } finally {
      salvando.value = false;
    }
  };

  return { salvando, salvar };
}

// Os caminhos para fora da página. Os dois voltam sozinhos para cá: depois de salvar a chave (ChaveDaIaDaConta, pelo
// voltarDaChave) e depois de ligar as ligações na aba da caixa (LigacoesDaCaixa), os dois lendo `voltar`.
// `resolverAChave(motivo)` é o mesmo caminho das ligações gravadas (#3508): sem crédito abre a cobrança da OpenAI (só lá
// se põe crédito); chave recusada vai à página da chave, que diz por que a pessoa está ali e volta para cá ao salvar.
export function useCaminhosDasLigacoes() {
  const router = useRouter();
  const route = useRoute();

  // `nome` (do agente) leva a página de lá a dizer de onde a pessoa veio e para onde volta.
  const colocarChave = nome =>
    router.push({
      name: 'settings_applications_integration',
      params: { integration_id: 'crm_kanban_ai' },
      query: { voltar: route.fullPath, ...(nome ? { nome } : {}) },
    });

  // `aba`: 'ligacoes' na WAHA; na caixa da API oficial, 'calls-configuration' (#3759). `jaAtende`: a regra do agente
  // já atende, e a aba, ao voltar, diz que nada mais falta.
  const abrirCaixa = (inboxId, nome, aba = 'ligacoes', jaAtende = false) =>
    router.push({
      name: 'settings_inbox_show',
      params: { inboxId, tab: aba },
      query: {
        voltar: route.fullPath,
        ...(nome ? { nome } : {}),
        ...(jaAtende ? { ja_atende: '1' } : {}),
      },
    });

  const resolverAChave = motivo => {
    const destino = destinoDaChave(motivo, route.fullPath);
    if (destino.link)
      window.open(destino.link, '_blank', 'noopener,noreferrer');
    else router.push(destino.rota);
  };

  return { colocarChave, abrirCaixa, resolverAChave };
}
