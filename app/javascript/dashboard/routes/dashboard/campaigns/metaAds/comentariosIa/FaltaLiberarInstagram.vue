<script setup>
// #4093: os comentários do Instagram ainda não chegam aqui. Um aviso só para todas as telas (o pronto da conexão, Seus
// posts, o post, a conversa e o anúncio), com um passo por vez e sem círculo: pedir vem antes de entrar.
// - pedir / copiar: a Meta ainda não concedeu a permissão. Quem libera é a nossa equipe, e o pedido sai pronto por e-mail
//   ou, na instalação sem e-mail de atendimento, para copiar (usePedidoDaLiberacao). Depois do toque, pediu / copiou.
// - entrar: a equipe liberou e mandou o link (`liberou`). A permissão só vem num login novo.
// - caiu: o login venceu (`motivo` 'login', do servidor). Entrou e continua vencido? Vira pedido.
// - nao_deu: voltou do login sem conectar, ou o login não abriu. Entrar de novo ou pedir ajuda.
// - sem_acesso: quem vê não pode entrar (useReconectar): copia o link de Seus posts para quem pode.
// Ele se arruma pela própria largura, não pela da janela: na conversa, a lista e o painel do contato tomam o lugar.
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { frontendURL } from 'dashboard/helper/URLHelper';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Button from 'dashboard/components-next/button/Button.vue';
import { useCopiarLink } from './useCopiarLink';
import { usePedidoDaLiberacao } from './usePedidoDaLiberacao';
import { useReconectar } from './useReconectar';

const props = defineProps({
  caixaId: { type: Number, default: null },
  // O @, sem o "@". Sem ele, vale o da caixa.
  perfil: { type: String, default: '' },
  // 'permission' ou 'login', do servidor.
  motivo: { type: String, default: 'permission' },
  // Para onde o login volta: { purpose, post_id | ad_id | conversation_id }. Sem ela, o aviso só pede: não há o que entrar.
  volta: { type: Object, default: null },
  // 'ok' ou 'nao_deu': a pessoa acabou de voltar do login (useVoltaDoInstagram).
  conexao: { type: String, default: '' },
  liberou: { type: Boolean, default: false },
  // Dentro de um cartão que já existe: sem moldura.
  dentro: { type: Boolean, default: false },
  // O botão embaixo do texto em qualquer largura.
  empilha: { type: Boolean, default: false },
  // Na conversa: uma linha, que abre e fecha.
  recolhe: { type: Boolean, default: false },
});
const emit = defineEmits(['pediu']);

const KEY = 'META_ADS_COMMENTS_AI.SCREEN.FALTA_LIBERAR';
const { t } = useI18n();
const route = useRoute();
const { isCloudFeatureEnabled } = useAccount();
const caixaPorId = useMapGetter('inboxes/getInbox');

const {
  acao,
  falha,
  indo,
  perfil: perfilDaCaixa,
  conectar,
} = useReconectar({
  inboxId: computed(() => props.caixaId),
  volta: () => props.volta,
  insiste: false,
});
const arroba = computed(() => props.perfil || perfilDaCaixa.value);

// Seus posts neste Instagram. Nulo quando a conta não tem a página ou a pessoa não vê a caixa.
const linkDeSeusPosts = (query = {}) => {
  const canal = caixaPorId.value(props.caixaId)?.channel_id;
  const temSeusPosts = [
    FEATURE_FLAGS.SEUS_POSTS,
    FEATURE_FLAGS.SEUS_POSTS_COMENTARIOS,
  ].every(flag => isCloudFeatureEnabled(flag));
  if (!temSeusPosts || !canal) return null;
  const caminho = frontendURL(`accounts/${route.params.accountId}/seus-posts`, {
    perfil: `instagram-${canal}`,
    ...query,
  });
  return `${window.location.origin}${caminho}`;
};
// O login que não abriu continua dito enquanto a pessoa tenta de novo.
const naoAbriu = ref(false);
const pediuAjuda = ref(false);

const pedido = reactive(
  usePedidoDaLiberacao(() => ({
    caso: naoAbriu.value && pediuAjuda.value ? 'login' : 'liberar',
    perfil: arroba.value,
    caixaId: props.caixaId,
    link: linkDeSeusPosts({ liberou: '1' }),
  }))
);

// Quem abre o link vê este mesmo aviso, já com o botão. Sem Seus posts, o link é o desta tela.
const linkParaQuemPode = () => linkDeSeusPosts() || window.location.href;
const { copiado: linkCopiado, copiar: copiarLink } =
  useCopiarLink(linkParaQuemPode);

const loginVenceu = computed(() => props.motivo === 'login');
const doLogin = computed(() => {
  if (!props.volta || pediuAjuda.value) return null;
  if (naoAbriu.value || props.conexao === 'nao_deu') return 'nao_deu';
  if (props.conexao === 'ok') return null;
  if (props.liberou) return 'entrar';
  return loginVenceu.value ? 'caiu' : null;
});
const estado = computed(() => {
  if (props.volta && acao.value !== 'instagram')
    return loginVenceu.value ? 'sem_acesso_caiu' : 'sem_acesso';
  if (doLogin.value) return doLogin.value;
  if (pedido.endereco) return pedido.tocou ? 'pediu' : 'pedir';
  return pedido.copiou ? 'copiou' : 'copiar';
});
watch(estado, valor => {
  if (['pediu', 'copiou'].includes(valor)) emit('pediu');
});
watch(falha, valor => {
  if (!valor) return;
  // O servidor recusou: tentar de novo não resolve, e o passo vira o pedido. Quem já estava no pedido lê que não deu.
  const jaPedia = ['pedir', 'copiar'].includes(estado.value);
  naoAbriu.value = true;
  pediuAjuda.value = valor === 'suporte' && !jaPedia;
});

const DO_INSTAGRAM = 'i-ri-instagram-line';
const ICONES = {
  pediu: 'i-lucide-mail',
  copiou: 'i-lucide-check',
  entrar: DO_INSTAGRAM,
  caiu: 'i-lucide-unplug',
  sem_acesso_caiu: 'i-lucide-unplug',
  nao_deu: 'i-lucide-circle-alert',
};
const icone = computed(() => ICONES[estado.value] || 'i-lucide-lock-keyhole');
const chave = computed(() => `${KEY}.${estado.value.toUpperCase()}`);
const texto = computed(() => {
  if (!['entrar', 'caiu', 'nao_deu'].includes(estado.value))
    return t(`${chave.value}.TEXTO`);
  return arroba.value
    ? t(`${chave.value}.TEXTO`, { perfil: arroba.value })
    : t(`${chave.value}.TEXTO_SEM_PERFIL`);
});

const botao = computed(() => {
  const label = t(`${chave.value}.BOTAO`);
  const feito = 'i-lucide-check';
  switch (estado.value) {
    case 'pedir':
      return { label, icon: 'i-lucide-mail', fazer: pedido.pedir };
    // Copiou com o e-mail à vista: o botão diz, por alguns segundos, e o endereço continua na tela.
    case 'pediu':
      return {
        leve: true,
        label: pedido.copiado
          ? t('META_ADS_COMMENTS_AI.SCREEN.PEDIDO.COPIADO')
          : label,
        icon: pedido.copiado ? feito : 'i-lucide-copy',
        fazer: pedido.copiar,
      };
    case 'copiar':
      return { label, icon: 'i-lucide-copy', fazer: pedido.copiar };
    case 'copiou':
      return { leve: true, label, icon: 'i-lucide-copy', fazer: pedido.copiar };
    case 'sem_acesso':
    case 'sem_acesso_caiu':
      return {
        label: linkCopiado.value ? t(`${KEY}.LINK_COPIADO`) : label,
        icon: linkCopiado.value ? feito : 'i-lucide-link',
        fazer: copiarLink,
      };
    default:
      return {
        label: indo.value ? t(`${KEY}.ABRINDO`) : label,
        icon: DO_INSTAGRAM,
        girando: indo.value,
        fazer: conectar,
      };
  }
});

const pedirAjuda = () => {
  pediuAjuda.value = true;
};
const link = computed(() => {
  if (!props.volta) return null;
  if (estado.value === 'nao_deu')
    return { label: t(`${KEY}.PEDIR_AJUDA`), fazer: pedirAjuda };
  // Acabou de entrar e nada mudou, ou o login não abre: entrar de novo seria um círculo. Fica só o pedido.
  if (props.conexao === 'ok' || pediuAjuda.value) return null;
  if (!['pedir', 'copiar'].includes(estado.value)) return null;
  return {
    label: t(`${KEY}.${indo.value ? 'ABRINDO' : 'JA_LIBEROU'}`),
    fazer: conectar,
  };
});

// Na conversa, a tarefa é responder a pessoa: o aviso começa fechado. Quem acabou de voltar do login o encontra aberto.
const aberto = ref(!props.recolhe || Boolean(props.conexao));

const naLinha = computed(() => !props.empilha && !props.recolhe);
// Sem o e-mail, no largo: o pedido e o botão na mesma linha, embaixo do texto.
const comOPedido = computed(() => estado.value === 'copiar');
const NO_LARGO = {
  grade: '[@container_(min-width:36rem)]:grid-cols-[minmax(0,1fr)_auto]',
  aoLado:
    '[@container_(min-width:36rem)]:col-start-2 [@container_(min-width:36rem)]:row-start-1 [@container_(min-width:36rem)]:self-center',
  duasLinhas: '[@container_(min-width:36rem)]:row-span-2',
  textoInteiro: '[@container_(min-width:36rem)]:col-span-2',
  aoLadoDoPedido:
    '[@container_(min-width:36rem)]:col-start-2 [@container_(min-width:36rem)]:self-center',
  link: '[@container_(min-width:36rem)]:col-start-1 [@container_(min-width:36rem)]:ms-[3.25rem] [@container_(min-width:36rem)]:justify-self-start',
};
const classesDoBotao = computed(() => {
  if (!naLinha.value) return props.recolhe ? 'max-w-sm' : '';
  if (comOPedido.value) return NO_LARGO.aoLadoDoPedido;
  return [NO_LARGO.aoLado, link.value && NO_LARGO.duasLinhas];
});
const FOCO =
  'focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand';
</script>

<template>
  <div class="w-full [container-type:inline-size]">
    <section
      data-falta-liberar
      :data-estado="estado"
      :aria-label="$t(`${chave}.TITULO`)"
      class="flex flex-col"
      :class="[
        !dentro && 'bg-n-solid-1 ring-1 ring-inset ring-n-weak',
        !dentro && !recolhe && 'rounded-2xl p-4',
        !dentro && !recolhe && '[@container_(min-width:36rem)]:p-6',
        recolhe && 'rounded-xl px-4',
        recolhe && aberto && 'pb-4',
      ]"
    >
      <button
        v-if="recolhe"
        type="button"
        data-falta-liberar-alternar
        :aria-expanded="aberto"
        class="flex min-h-12 w-full items-center gap-2 border-0 bg-transparent p-0 text-start text-base font-medium text-n-slate-12"
        :class="FOCO"
        @click="aberto = !aberto"
      >
        <span
          class="size-5 shrink-0"
          :class="[
            icone,
            estado === 'copiou' ? 'text-n-teal-11' : 'text-n-amber-11',
          ]"
          aria-hidden="true"
        />
        <span class="min-w-0 flex-1">{{ $t(`${chave}.TITULO`) }}</span>
        <span
          class="size-5 shrink-0 text-n-slate-11"
          :class="aberto ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
          aria-hidden="true"
        />
      </button>
      <div
        v-if="aberto"
        class="grid items-start gap-x-6 gap-y-4"
        :class="naLinha && NO_LARGO.grade"
      >
        <div
          class="flex min-w-0 items-start gap-3"
          :class="naLinha && comOPedido && NO_LARGO.textoInteiro"
        >
          <span
            v-if="!recolhe"
            class="grid size-10 shrink-0 place-items-center rounded-xl"
            :class="
              estado === 'copiou'
                ? 'bg-n-teal-3 text-n-teal-11'
                : 'bg-n-amber-4 text-n-amber-11'
            "
            aria-hidden="true"
          >
            <span class="size-5" :class="icone" />
          </span>
          <div
            role="status"
            class="flex min-w-0 flex-1 flex-col gap-2 text-start"
          >
            <h2
              v-if="!recolhe"
              data-falta-liberar-titulo
              class="m-0 text-lg font-semibold leading-6 text-n-slate-12"
            >
              {{ $t(`${chave}.TITULO`) }}
            </h2>
            <p
              data-falta-liberar-texto
              class="m-0 text-pretty text-base leading-6 text-n-slate-11"
            >
              {{ texto }}
            </p>
            <p
              v-if="estado === 'pediu'"
              class="m-0 text-base leading-6 text-n-slate-11"
            >
              {{ $t(`${chave}.NAO_ABRIU`) }}
              <span
                data-falta-liberar-email
                class="block select-all break-all font-medium text-n-slate-12"
              >
                {{ pedido.endereco }}
              </span>
            </p>
          </div>
        </div>
        <p
          v-if="comOPedido"
          data-falta-liberar-pedido
          class="m-0 select-all text-pretty break-words rounded-xl bg-n-alpha-1 p-3 text-start text-base leading-6 text-n-slate-11"
          :class="recolhe ? 'max-w-sm' : 'ms-[3.25rem]'"
        >
          {{ pedido.frase }}
        </p>
        <Button
          type="button"
          data-falta-liberar-botao
          :icon="botao.icon"
          :label="botao.label"
          :variant="botao.leve ? 'faded' : 'solid'"
          :color="botao.leve ? 'slate' : 'blue'"
          :is-loading="botao.girando"
          class="!min-h-12 w-full !rounded-xl !text-base"
          :class="classesDoBotao"
          @click="botao.fazer()"
        />
        <button
          v-if="link"
          type="button"
          data-falta-liberar-link
          class="-my-1 inline-flex min-h-11 items-center justify-center rounded-lg border-0 bg-transparent p-0 text-center text-base font-medium text-n-blue-11 hover:underline"
          :class="[
            FOCO,
            naLinha && NO_LARGO.link,
            recolhe && 'w-full max-w-sm',
          ]"
          @click="link.fazer()"
        >
          {{ link.label }}
        </button>
      </div>
    </section>
  </div>
</template>
