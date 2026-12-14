import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { usePodeAbrir } from 'dashboard/components-next/sidebar/fork/usePodeAbrir';
import { useOnboardingTrail } from 'dashboard/composables/useOnboardingTrail';
import { useMenuPublicado } from 'dashboard/components-next/sidebar/fork/menuPublicado';
import { FILHOS_CONHECIDOS } from 'dashboard/components-next/sidebar/forkSidebarMenu';
import { GRUPOS_DE_CARTOES } from './cartoes';
import { normalizar } from 'dashboard/helper/normalizarTexto';
import { passosPendentes } from 'dashboard/components-next/sidebar/fork/trilhaBasica';
import { agenteIaPorCaixaLigado } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useAgenteIaPorCaixa';

// Os cartões da página inicial de Configurações (#1617): quais a pessoa vê, para onde levam, e o estado de
// cada um com o dado que já está à mão (a trilha de Primeiros passos e as listas que o menu já carrega).

const CONTAGENS = {
  caixas: 'inboxes/getInboxes',
  usuarios: 'agents/getAgents',
  times: 'teams/getTeams',
  etiquetas: 'labels/getLabels',
};

// Sem acento e sem maiúscula (#3614: em helper, para a lista de canais usar sem carregar os cartões).
export { normalizar };

// O que a instalação precisa ter ligado para a tela do cartão abrir (o beforeEnter da rota confere o mesmo).
const EXIGENCIAS = {
  crm: () => window.globalConfig?.CRM_KANBAN_ENABLED === 'true',
  campanhasPorEmail: () =>
    window.globalConfig?.EMAIL_CAMPAIGN_ENABLED === 'true' &&
    window.globalConfig?.CRM_KANBAN_ENABLED === 'true',
  semAgenteIaPorCaixa: store =>
    !agenteIaPorCaixaLigado(
      store.getters['accounts/getAccount']?.(store.getters.getCurrentAccountId)
    ),
};

const minuscula = texto =>
  texto ? texto.charAt(0).toLocaleLowerCase('pt-BR') + texto.slice(1) : '';

export function useCartoes() {
  const { t } = useI18n();
  const store = useStore();
  const { podeAbrir } = usePodeAbrir();
  const menu = useMenuPublicado();
  const trilha = useOnboardingTrail();
  const termo = ref('');

  onMounted(() => {
    trilha.carregar();
    store.dispatch('agents/get');
  });

  // Itens do menu de sempre por `name`: os do topo e os filhos de Configurações.
  const indice = computed(() => {
    const mapa = new Map();
    (menu.value || []).forEach(item => {
      mapa.set(item.name, item);
      if (item.name === 'Settings') {
        (item.children || []).forEach(filho => mapa.set(filho.name, filho));
      }
    });
    return mapa;
  });

  const destinoDe = item =>
    item.to || (item.children || []).find(filho => podeAbrir(filho.to))?.to;

  const passoDe = id => trilha.passos.value.find(passo => passo.id === id);

  const contar = chave => {
    const lista = store.getters[CONTAGENS[chave]];
    return Array.isArray(lista) ? lista.length : 0;
  };

  // Canais que precisam da pessoa, com o que já vem na lista de caixas do menu, sem chamada nova (#3614): login pedido de
  // novo (`reauthorization_required`) ou WhatsApp do celular desconectado (`waha_desconectada`). Em conserto
  // (`engine_issue`) fica de fora: o problema é nosso e a pessoa não tem o que fazer. A caixa que nunca se conectou conta
  // (diferente da faixa da lista de conversas): ela não funciona, e o cartão leva à tela onde se lê o QR.
  const precisaDaPessoa = caixa =>
    caixa.reauthorization_required ||
    caixa.waha_nunca_conectada ||
    (caixa.waha_desconectada && caixa.waha_motivo !== 'engine_issue');
  const comProblema = () =>
    (store.getters['inboxes/getInboxes'] || []).filter(precisaDaPessoa).length;

  // Estado do cartão: o que falta (âmbar), erro (vermelho), pronto (verde) ou só um dado (neutro).
  const estadoDe = cartao => {
    if (cartao.trilha) {
      const faltam = passosPendentes(trilha.passos.value);
      return faltam > 0
        ? {
            tipo: 'falta',
            texto: t(
              'SETTINGS_INICIO.PASSOS_FALTAM',
              { count: faltam },
              faltam
            ),
          }
        : { tipo: 'pronto', texto: t('SETTINGS_INICIO.TUDO_PRONTO') };
    }
    const passo = cartao.passo ? passoDe(cartao.passo) : null;
    const quebradas = cartao.saude ? comProblema() : 0;
    if (quebradas > 0) {
      return {
        tipo: 'erro',
        texto: t(
          'SETTINGS_INICIO.PRECISA_ATENCAO',
          { count: quebradas },
          quebradas
        ),
      };
    }
    if (passo?.status === 'pendente') {
      return {
        tipo: 'falta',
        texto: t('SETTINGS_INICIO.FALTA', { item: minuscula(passo.titulo) }),
      };
    }
    if (cartao.contagem) {
      const numero = contar(cartao.contagem);
      return {
        tipo: numero > 0 || passo ? 'pronto' : 'neutro',
        texto: t(
          `SETTINGS_INICIO.CONTAGEM.${cartao.contagem}`,
          { count: numero },
          numero
        ),
      };
    }
    if (passo) return { tipo: 'pronto', texto: t('SETTINGS_INICIO.PRONTO') };
    if (cartao.nota) {
      return {
        tipo: 'neutro',
        texto: t(`SETTINGS_INICIO.NOTAS.${cartao.nota}`),
      };
    }
    return null;
  };

  const destinoDoCartao = cartao => {
    if (cartao.rota) return { name: cartao.rota };
    const item = indice.value.get(cartao.origem);
    return item && destinoDe(item);
  };

  const montarCartao = (cartao, grupo) => {
    if (cartao.exige && !EXIGENCIAS[cartao.exige](store, trilha.passos.value))
      return null;
    const to = destinoDoCartao(cartao);
    if (!to || !podeAbrir(to)) return null;
    return {
      id: cartao.id,
      grupo,
      to,
      icone: cartao.icone,
      titulo: t(`SETTINGS_INICIO.CARTOES.${cartao.id}.TITULO`),
      texto: t(`SETTINGS_INICIO.CARTOES.${cartao.id}.TEXTO`),
      estado: estadoDe(cartao),
    };
  };

  // Configuração nova do Chatwoot que ainda não tem cartão: aparece em "Outros", nunca some.
  const outros = computed(() =>
    (indice.value.get('Settings')?.children || [])
      .filter(filho => !FILHOS_CONHECIDOS.Settings.includes(filho.name))
      .filter(filho => podeAbrir(filho.to))
      .map(filho => ({
        id: filho.name,
        grupo: 'OUTROS',
        to: filho.to,
        icone:
          typeof filho.icon === 'string' ? filho.icon : 'i-lucide-settings',
        titulo: filho.label,
        texto: t('SETTINGS_INICIO.OUTRO_ITEM'),
        estado: null,
      }))
  );

  const grupos = computed(() => {
    const montados = GRUPOS_DE_CARTOES.map(grupo => ({
      id: grupo.id,
      titulo: t(`SETTINGS_INICIO.GRUPOS.${grupo.id}`),
      cartoes: grupo.cartoes
        .map(cartao => montarCartao(cartao, grupo.id))
        .filter(Boolean),
    }));
    if (outros.value.length) {
      montados.push({
        id: 'OUTROS',
        titulo: t('SETTINGS_INICIO.GRUPOS.OUTROS'),
        cartoes: outros.value,
      });
    }
    return montados.filter(grupo => grupo.cartoes.length);
  });

  const termoNormalizado = computed(() => normalizar(termo.value));
  const buscando = computed(() => termoNormalizado.value.length > 0);

  const gruposFiltrados = computed(() => {
    if (!buscando.value) return grupos.value;
    return grupos.value
      .map(grupo => ({
        ...grupo,
        cartoes: grupo.cartoes.filter(cartao =>
          normalizar(
            `${cartao.titulo} ${cartao.texto} ${grupo.titulo}`
          ).includes(termoNormalizado.value)
        ),
      }))
      .filter(grupo => grupo.cartoes.length);
  });

  const encontrados = computed(() =>
    gruposFiltrados.value.reduce(
      (soma, grupo) => soma + grupo.cartoes.length,
      0
    )
  );

  // "Comece por aqui": só a primeira pendência, na ordem dos cartões. O cartão Primeiros passos (#3661, agora
  // sempre na página) resume a trilha, então vem por último: primeiro o passo concreto; ele só aparece quando a
  // pendência é um passo sem cartão próprio (ex.: a primeira campanha), para a página nunca dizer "tudo pronto"
  // com passo faltando.
  const primeiraPendencia = computed(() => {
    const pendentes = grupos.value
      .flatMap(grupo => grupo.cartoes)
      .filter(cartao => ['erro', 'falta'].includes(cartao.estado?.tipo));
    return (
      pendentes.find(cartao => cartao.id !== 'PRIMEIROS_PASSOS') ||
      pendentes[0] ||
      null
    );
  });

  const carregado = computed(() => Boolean(menu.value));

  return {
    termo,
    buscando,
    grupos: gruposFiltrados,
    encontrados,
    primeiraPendencia,
    trilhaCarregada: computed(() => trilha.total.value > 0),
    carregado,
  };
}
