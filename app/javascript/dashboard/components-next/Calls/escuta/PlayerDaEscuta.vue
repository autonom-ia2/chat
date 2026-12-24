<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  ref,
  useTemplateRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useNow, useWindowSize } from '@vueuse/core';
import { useMapGetter } from 'dashboard/composables/store';
import { ESTADOS_DA_ESCUTA, useEscutaStore } from 'dashboard/stores/escuta';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { useCallsStore } from 'dashboard/stores/calls';
import {
  CONVERSATION_PERMISSIONS,
  ROLES,
} from 'dashboard/constants/permissions';
import {
  getUserPermissions,
  hasPermissions,
} from 'dashboard/helper/permissionsHelper';
import { AINDA_TOCANDO } from 'dashboard/components-next/call/waha/estados';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import NivelDoLado from './NivelDoLado.vue';
import {
  comNivel,
  historicoVazio,
  listaDeNomes,
  tempoDecorrido,
} from './escuta';

// O player de quem ouve uma ligação ao vivo (#3890). Fica no painel todo (não só na página Ligações) e diminui para uma
// barra fina, para a pessoa ver a conversa e o CRM sem parar de ouvir. Nunca pede o microfone.
const escuta = useEscutaStore();
const ligacoes = useLigacoesWahaStore();
const router = useRouter();
const accountId = useMapGetter('getCurrentAccountId');
const usuario = useMapGetter('getCurrentUser');
const chamadas = useCallsStore();
// Quem só tem "Ouvir ligações ao vivo" na função não abre a conversa: o botão nem aparece (a rota o mandaria embora).
const podeVerConversa = computed(() =>
  hasPermissions(
    // as mesmas da rota da conversa: quem só lê as conversas da caixa (#1800) também abre
    [...ROLES, ...CONVERSATION_PERMISSIONS, 'conversation_view'],
    getUserPermissions(usuario.value, accountId.value)
  )
);
const { t, locale } = useI18n();
const tx = (chave, valores) => t(`LIGACAO_NO_PAINEL.ESCUTA.${chave}`, valores);

const E = ESTADOS_DA_ESCUTA;
const { width } = useWindowSize();
const celular = computed(() => width.value < 768);
const agora = useNow({ interval: 1000 });

const ligacao = computed(() => escuta.ligacao);
const ia = computed(() => ligacao.value?.atende.tipo === 'agente_ia');
const cliente = computed(() => ligacao.value?.cliente.nome || '');
// Ninguém da plataforma consta como quem atende (o instante entre atender e registrar): "alguém da equipe".
const semAtendente = computed(() => !ia.value && !ligacao.value?.atende.nome);
const atende = computed(
  () =>
    ligacao.value?.atende.nome ||
    (ia.value ? tx('AGENTE_IA') : tx('ALGUEM_DA_EQUIPE'))
);
const espera = computed(() => Boolean(ligacao.value?.emEsperaDesde));
// No medidor cabe o primeiro nome (o nome inteiro está logo acima).
const primeiroNome = computed(() => atende.value.split(' ')[0]);

const subtitulo = computed(() => {
  const caixa = ligacao.value?.caixa || '';
  if (semAtendente.value) return tx('COM_EQUIPE', { caixa });
  if (!ia.value) return tx('COM_PESSOA', { nome: atende.value, caixa });
  return ligacao.value.atende.nome
    ? tx('COM_IA', { nome: ligacao.value.atende.nome, caixa })
    : tx('COM_IA_SEM_NOME', { caixa });
});

const tempo = computed(() =>
  ligacao.value?.inicio
    ? tempoDecorrido((agora.value - ligacao.value.inicio) / 1000)
    : ''
);

// Uma ligação tocando para quem ouve: o player diminui e o cartão que toca fica na frente.
const chegou = computed(() =>
  ligacoes.ligacoes.some(l => AINDA_TOCANDO.includes(l.estado))
);
watch(chegou, tocando => {
  if (tocando) escuta.chegouLigacao();
});
// Quem ouve atendeu (ou ligou), numa ligação do WhatsApp pelo painel ou da API oficial/Twilio: a escuta para, e um
// aviso diz por quê.
watch(
  () => Boolean(ligacoes.emCurso) || chamadas.hasActiveCall,
  emLigacao => {
    if (emLigacao) escuta.atendeu();
  }
);

// O player sai da tela (página de upgrade, saída da conta): o som não pode seguir sem um jeito de parar.
onBeforeUnmount(() => escuta.parar());

// O medidor de cada lado: os últimos níveis que chegaram.
const historico = ref({
  cliente: historicoVazio(),
  atendente: historicoVazio(),
});
watch(
  () => escuta.niveis,
  niveis => {
    historico.value = {
      cliente: comNivel(historico.value.cliente, niveis.cliente),
      atendente: comNivel(historico.value.atendente, niveis.atendente),
    };
  }
);
const ajuda = ref(false);
watch(
  () => ligacao.value?.id,
  () => {
    historico.value = {
      cliente: historicoVazio(),
      atendente: historicoVazio(),
    };
    ajuda.value = false;
  }
);

const ouvindo = computed(() => escuta.estado === E.OUVINDO);

const verConversa = () => {
  const id = ligacao.value?.conversationDisplayId;
  if (!id) return;
  router.push({
    name: 'inbox_conversation',
    params: { accountId: accountId.value, conversation_id: id },
  });
  if (escuta.aoVivo) escuta.diminuir();
  else escuta.parar();
};

const ACOES = {
  fechar: () => escuta.parar(),
  parar: () => escuta.parar(),
  verConversa,
  deNovo: () => escuta.recomecar(),
};

const botao = (chave, acao, cor = 'slate', icone = undefined) => ({
  label: tx(chave),
  acao,
  cor,
  icone,
});

// Cada estado que não é "ouvindo" diz o que aconteceu e o que fazer: nunca um beco sem saída.
const aviso = computed(() => {
  const nomes = { cliente: cliente.value, atende: atende.value };
  const verOuFechar = [
    botao('FECHAR', 'fechar'),
    ...(ligacao.value?.conversationDisplayId && podeVerConversa.value
      ? [
          botao(
            'VER_A_CONVERSA',
            'verConversa',
            'teal',
            'i-lucide-message-circle'
          ),
        ]
      : []),
  ];
  switch (escuta.estado) {
    case E.CONECTANDO:
      return {
        carregando: true,
        titulo: tx('CONECTANDO_TITULO'),
        texto: tx('CONECTANDO_TEXTO'),
        botoes: [botao('CANCELAR', 'parar')],
      };
    case E.RECONECTANDO:
      return {
        carregando: true,
        titulo: tx('RECONECTANDO_TITULO'),
        texto: tx('RECONECTANDO_TEXTO', nomes),
        botoes: [
          botao('PARAR_DE_OUVIR', 'parar', 'slate', 'i-ph-ear-slash-bold'),
        ],
      };
    case E.NAO_DEU:
      return {
        icone: 'i-ph-speaker-slash-bold',
        cor: 'text-n-amber-11',
        titulo: tx('NAO_DEU_TITULO'),
        texto: tx('NAO_DEU_TEXTO', nomes),
        botoes: [
          botao('FECHAR', 'fechar'),
          botao('OUVIR_DE_NOVO', 'deNovo', 'teal', 'i-ph-headphones-bold'),
        ],
      };
    case E.NAO_ATENDIDA:
      return {
        icone: 'i-ph-phone-call-bold',
        cor: 'text-n-teal-11',
        titulo: tx('NAO_ATENDIDA_TITULO'),
        texto: tx('NAO_ATENDIDA_TEXTO'),
        botoes: [
          botao('FECHAR', 'fechar'),
          botao('OUVIR_DE_NOVO', 'deNovo', 'teal', 'i-ph-headphones-bold'),
        ],
      };
    case E.LOTADA:
      return {
        icone: 'i-ph-users-three-bold',
        cor: 'text-n-slate-11',
        titulo: tx('LOTADA_TITULO', { count: escuta.agora.maximo }),
        texto: tx('LOTADA_TEXTO'),
        botoes: [botao('FECHAR', 'fechar')],
      };
    case E.SEM_RECURSO:
      return {
        icone: 'i-ph-clock-bold',
        cor: 'text-n-slate-11',
        titulo: tx('SEM_RECURSO_TITULO'),
        texto: tx('SEM_RECURSO_TEXTO'),
        botoes: [botao('FECHAR', 'fechar')],
      };
    case E.TERMINOU:
      return {
        icone: 'i-ph-check-circle-bold',
        cor: 'text-n-teal-11',
        titulo: tx('TERMINOU_TITULO'),
        texto:
          escuta.duracao === null
            ? tx('ACABOU_TEXTO', nomes)
            : tx('TERMINOU_TEXTO', {
                ...nomes,
                duracao: tempoDecorrido(escuta.duracao),
              }),
        botoes: verOuFechar,
      };
    case E.ACABOU:
      return {
        icone: 'i-ph-phone-x-bold',
        cor: 'text-n-slate-11',
        titulo: tx('ACABOU_TITULO'),
        texto: tx('ACABOU_TEXTO', nomes),
        botoes: verOuFechar,
      };
    case E.OUTRA_JANELA:
      return {
        icone: 'i-ph-browsers-bold',
        cor: 'text-n-slate-11',
        titulo: tx('OUTRA_JANELA_TITULO'),
        texto: tx('OUTRA_JANELA_TEXTO'),
        botoes: [
          botao('FECHAR', 'fechar'),
          botao('OUVIR_AQUI', 'deNovo', 'teal', 'i-ph-headphones-bold'),
        ],
      };
    case E.SEM_PERMISSAO:
      return {
        icone: 'i-ph-lock-simple-bold',
        cor: 'text-n-amber-11',
        titulo: tx('SEM_PERMISSAO_TITULO'),
        texto: escuta.administradores.length
          ? tx('SEM_PERMISSAO_TEXTO', {
              nomes: listaDeNomes(escuta.administradores, locale.value),
            })
          : tx('SEM_PERMISSAO_SEM_NOME'),
        botoes: [botao('FECHAR', 'fechar')],
      };
    default:
      return null;
  }
});

const mudarVolume = evento =>
  escuta.mudarVolume(Number(evento.target.value) / 100);

// A barra fina diz em que pé o som está.
const textoDaBarra = computed(() => {
  if (escuta.pausado) return tx('BARRA_PAUSADO');
  if (escuta.estado === E.CONECTANDO) return tx('BARRA_CONECTANDO');
  if (escuta.estado === E.RECONECTANDO) return tx('BARRA_RECONECTANDO');
  return tx('OUVINDO');
});

// O que o leitor de tela anuncia: uma região sempre montada, cujo texto muda.
const anuncio = computed(() => {
  if (escuta.avisoDeAtender) return tx('ATENDEU_TITULO');
  if (escuta.pausado) return tx('PAUSADO_TITULO');
  if (aviso.value) return aviso.value.titulo;
  if (ouvindo.value && espera.value)
    return tx('ESPERA_TITULO', { cliente: cliente.value });
  return ouvindo.value ? tx('VOCE_ESTA_OUVINDO') : '';
});

// O foco acompanha o player só quando a pessoa agiu (escuta.focar): ao abrir vai para o cartão, ao diminuir para a
// barra. O que muda sozinho é dito pela região aria-live.
const cartao = useTemplateRef('cartao');
const barra = useTemplateRef('barra');
watch(
  () => escuta.focar,
  async () => {
    await nextTick();
    if (!escuta.ativo) return;
    (escuta.aberto ? cartao : barra).value?.focus({ preventScroll: true });
  }
);
</script>

<template>
  <p class="sr-only" aria-live="polite">{{ anuncio }}</p>
  <div
    v-if="escuta.ativo || escuta.avisoDeAtender"
    class="fixed z-40 flex flex-col gap-3"
    :class="
      celular
        ? escuta.aberto
          ? 'inset-x-2 bottom-[calc(0.5rem+var(--guia-embaixo,0px))]'
          : 'inset-x-2 bottom-[calc(5rem+var(--guia-embaixo,0px))]'
        : 'bottom-[calc(1.5rem+var(--guia-embaixo,0px))] end-[calc(1.5rem+var(--guia-ao-lado,0px))] w-[22.5rem] max-w-[calc(100vw-3rem-var(--guia-ao-lado,0px))]'
    "
  >
    <!-- Depois de atender: some sozinho -->
    <div
      v-if="escuta.avisoDeAtender"
      class="dark flex items-start gap-3 p-3 rounded-xl bg-n-call-widget shadow-xl outline outline-1 outline-n-call-widget-border"
      role="status"
    >
      <Icon
        icon="i-ph-ear-slash-bold"
        class="size-5 shrink-0 mt-0.5 text-n-slate-11"
      />
      <div class="flex flex-col gap-1 min-w-0">
        <p class="mb-0 text-sm font-medium text-n-call-widget-text">
          {{ tx('ATENDEU_TITULO') }}
        </p>
        <p class="mb-0 text-sm text-n-call-widget-sub-text">
          {{ tx('ATENDEU_TEXTO', escuta.avisoDeAtender) }}
        </p>
      </div>
    </div>

    <template v-else-if="ligacao">
      <!-- Barra fina: o player diminuído, para usar o painel enquanto ouve -->
      <div
        v-if="!escuta.aberto && escuta.aoVivo"
        ref="barra"
        tabindex="-1"
        class="dark flex items-center gap-3 h-14 ps-3 pe-2 bg-n-call-widget rounded-2xl shadow-xl outline outline-1 outline-n-call-widget-border focus:outline-none"
        role="region"
        :aria-label="tx('PLAYER', { nome: cliente })"
      >
        <Icon
          icon="i-ph-headphones-bold"
          class="size-4 shrink-0 text-n-iris-11"
        />
        <span class="flex-1 min-w-0 truncate text-sm text-n-call-widget-text">
          <span
            class="font-medium"
            :class="
              ouvindo && !escuta.pausado ? 'text-n-iris-11' : 'text-n-amber-11'
            "
          >
            {{ textoDaBarra }}
          </span>
          <template v-if="ouvindo && !escuta.pausado">
            {{ tx('BARRA_CLIENTE', { cliente }) }}
          </template>
        </span>
        <NextButton
          :label="tx('ABRIR')"
          slate
          faded
          sm
          class="!h-11"
          @click="escuta.abrir()"
        />
        <NextButton
          :label="tx('PARAR')"
          icon="i-ph-ear-slash-bold"
          slate
          sm
          class="!h-11"
          @click="escuta.parar()"
        />
      </div>

      <div
        v-else
        ref="cartao"
        tabindex="-1"
        class="dark flex flex-col gap-4 p-4 max-h-[calc(100dvh-1rem)] overflow-y-auto bg-n-call-widget rounded-2xl shadow-xl outline outline-1 outline-n-call-widget-border focus:outline-none"
        role="region"
        :aria-label="tx('PLAYER', { nome: cliente })"
      >
        <!-- O que é esta janela -->
        <div class="flex items-center gap-2 min-w-0">
          <Icon
            icon="i-ph-headphones-bold"
            class="size-4 shrink-0 text-n-iris-11"
          />
          <span
            class="text-sm font-medium text-n-call-widget-text flex-1 min-w-0 truncate"
          >
            {{
              ouvindo && !escuta.pausado
                ? tx('VOCE_ESTA_OUVINDO')
                : tx('OUVIR_A_LIGACAO')
            }}
          </span>
          <span
            v-if="ouvindo && tempo && !escuta.pausado"
            class="flex items-center gap-1.5 text-sm font-medium text-n-teal-11 tabular-nums shrink-0"
          >
            <span
              class="size-2 rounded-full bg-current animate-pulse motion-reduce:animate-none"
              aria-hidden="true"
            />
            {{ tempo }}
          </span>
          <button
            v-if="ouvindo"
            type="button"
            class="flex items-center justify-center size-11 -me-2 -my-2 rounded-full text-n-call-widget-sub-text hover:bg-n-alpha-2"
            :aria-label="tx('DIMINUIR')"
            @click="escuta.diminuir()"
          >
            <Icon icon="i-ph-arrows-in-simple-bold" class="size-4" />
          </button>
        </div>

        <!-- Quem está na ligação -->
        <div class="flex items-center gap-3 min-w-0">
          <Avatar
            :src="ligacao.cliente.avatar"
            :name="cliente"
            :size="44"
            rounded-full
          />
          <div class="min-w-0 flex-1">
            <p
              class="mb-0 text-base font-medium text-n-call-widget-text truncate tracking-tight"
            >
              {{ cliente }}
            </p>
            <p class="mb-0 text-sm text-n-call-widget-sub-text truncate">
              {{ subtitulo }}
            </p>
          </div>
        </div>

        <!-- Ouvindo: o som de cada lado -->
        <template v-if="ouvindo">
          <!-- O aparelho pausou o som: um toque traz de volta -->
          <div
            v-if="escuta.pausado"
            class="flex flex-col gap-3 p-3 rounded-xl bg-n-amber-3 outline outline-1 outline-n-amber-6"
          >
            <div class="flex items-start gap-3">
              <Icon
                icon="i-ph-speaker-slash-bold"
                class="size-5 shrink-0 mt-0.5 text-n-amber-11"
              />
              <div class="flex flex-col gap-1 min-w-0">
                <p class="mb-0 text-sm font-medium text-n-call-widget-text">
                  {{ tx('PAUSADO_TITULO') }}
                </p>
                <p class="mb-0 text-sm text-n-call-widget-sub-text">
                  {{ tx('PAUSADO_TEXTO') }}
                </p>
              </div>
            </div>
            <NextButton
              :label="tx('OUVIR_DE_NOVO')"
              icon="i-ph-headphones-bold"
              teal
              class="!h-11"
              @click="escuta.retomar()"
            />
          </div>
          <div v-if="espera" class="flex flex-col gap-1 -mb-1">
            <p
              class="mb-0 flex items-center gap-2 text-sm font-medium text-n-amber-11"
            >
              <Icon icon="i-ph-music-notes-bold" class="size-4 shrink-0" />
              {{ tx('ESPERA_TITULO', { cliente }) }}
            </p>
            <p class="mb-0 text-sm text-n-call-widget-text">
              {{ tx('ESPERA_TEXTO', { atende }) }}
            </p>
          </div>
          <div
            class="flex flex-col gap-2 p-3 rounded-xl bg-n-alpha-2 outline outline-1 outline-n-alpha-3"
          >
            <NivelDoLado
              :rotulo="tx('LADO_CLIENTE')"
              :niveis="historico.cliente"
              :calado="espera"
            />
            <NivelDoLado
              :rotulo="espera ? tx('LADO_EQUIPE') : primeiroNome"
              :niveis="historico.atendente"
            />
          </div>

          <label v-if="!celular" class="flex items-center gap-3 h-4">
            <Icon
              icon="i-ph-speaker-high-bold"
              class="size-4 shrink-0 text-n-call-widget-sub-text"
            />
            <span class="sr-only">{{ tx('VOLUME') }}</span>
            <input
              type="range"
              min="0"
              max="100"
              :value="Math.round(escuta.volume * 100)"
              class="flex-1 h-4 accent-n-slate-11"
              @input="mudarVolume"
            />
          </label>

          <!-- Garantia: o microfone não é usado, e quem sabe da escuta -->
          <p
            class="mb-0 flex items-start gap-2 text-sm text-n-call-widget-sub-text"
          >
            <Icon
              icon="i-ph-microphone-slash-bold"
              class="size-4 shrink-0 mt-0.5"
            />
            {{
              ia
                ? tx('MICROFONE_IA', { cliente })
                : semAtendente
                  ? tx('MICROFONE_NINGUEM')
                  : tx('MICROFONE_PESSOA', { atende, cliente })
            }}
          </p>

          <div
            v-if="ajuda"
            class="flex flex-col gap-2 p-3 rounded-xl bg-n-alpha-2 outline outline-1 outline-n-alpha-3"
          >
            <p class="mb-0 text-sm font-medium text-n-call-widget-text">
              {{ tx('AJUDA_TITULO') }}
            </p>
            <p class="mb-0 text-sm text-n-call-widget-sub-text">
              {{ tx('AJUDA_TEXTO') }}
            </p>
            <p class="mb-0 text-sm text-n-call-widget-sub-text">
              {{ tx('AJUDA_PARADO') }}
            </p>
          </div>
          <button
            v-else
            type="button"
            class="self-start -my-2 min-h-11 text-sm text-n-call-widget-sub-text underline underline-offset-2"
            @click="ajuda = true"
          >
            {{ tx('AJUDA_BOTAO') }}
          </button>

          <div class="flex items-center gap-2">
            <NextButton
              v-if="ligacao.conversationDisplayId && podeVerConversa"
              :label="tx('VER_A_CONVERSA')"
              icon="i-lucide-message-circle"
              slate
              faded
              class="flex-1 !h-11"
              @click="verConversa"
            />
            <NextButton
              :label="tx('PARAR_DE_OUVIR')"
              icon="i-ph-ear-slash-bold"
              slate
              class="flex-1 !h-11"
              @click="escuta.parar()"
            />
          </div>
        </template>

        <!-- Conectando, voltando e as falhas: sempre com um caminho -->
        <template v-else-if="aviso">
          <div
            class="flex items-start gap-3 p-3 rounded-xl bg-n-alpha-2 outline outline-1 outline-n-alpha-3"
          >
            <span
              v-if="aviso.carregando"
              class="size-5 mt-0.5 shrink-0 rounded-full border-2 border-n-teal-10 border-t-transparent animate-spin motion-reduce:animate-none"
              aria-hidden="true"
            />
            <Icon
              v-else
              :icon="aviso.icone"
              class="size-5 shrink-0 mt-0.5"
              :class="aviso.cor"
            />
            <div class="flex flex-col gap-1 min-w-0">
              <p class="mb-0 text-sm font-medium text-n-call-widget-text">
                {{ aviso.titulo }}
              </p>
              <p class="mb-0 text-sm text-n-call-widget-sub-text">
                {{ aviso.texto }}
              </p>
            </div>
          </div>
          <div class="flex items-center gap-2">
            <NextButton
              v-for="b in aviso.botoes"
              :key="b.acao"
              :label="b.label"
              :icon="b.icone"
              :teal="b.cor === 'teal'"
              :slate="b.cor === 'slate'"
              :faded="b.cor === 'slate'"
              class="flex-1 !h-11"
              @click="ACOES[b.acao]()"
            />
          </div>
        </template>
      </div>
    </template>
  </div>
</template>
