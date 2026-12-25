<script setup>
import { computed, onBeforeUnmount, onMounted, provide, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore } from 'vuex';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import { useAccount } from 'dashboard/composables/useAccount';
import { useOcuparCantoDaBolinha } from 'dashboard/components/autonomia/guide/cantoDaBolinha';
import { useTelaComGuia } from 'dashboard/components/autonomia/guide/telaComGuia';
import BarraDoGuia from '../com-guia/BarraDoGuia.vue';
import LogoDaEmpresa from '../com-guia/LogoDaEmpresa.vue';
import CenaEmDia from './CenaEmDia.vue';
import CenaEsperando from './CenaEsperando.vue';
import CenaLiberar from './CenaLiberar.vue';
import { useAvisos } from './useAvisos';

// #4087 (5.10) — o primeiro dia de quem não administra a conta: um toque para
// responder quem espera. A tela pergunta ao servidor e muda de cena sozinha.
const props = defineProps({
  // O que o servidor disse na entrada (Onboarding::PrimeiroDia).
  inicio: { type: Object, required: true },
});
// `encerrar`: não volta mais. `depois`: volta na próxima entrada.
const emit = defineEmits(['encerrar', 'depois']);

const INTERVALO = 5000;
const SEM_CANAL = ['sem_canal', 'sem_whatsapp'];

const { t } = useI18n();
const router = useRouter();
const store = useStore();
const { currentAccount, accountScopedRoute } = useAccount();
const { estado: avisos, ligar } = useAvisos();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.COLEGA.${chave}`, dados || {});

// No celular, o botão da cena mora no painel do Guia.
const acaoNoPainel = ref(null);
provide('acaoNoPainel', acaoNoPainel);

const dia = ref(props.inicio);
const semCanal = computed(() => SEM_CANAL.includes(dia.value.situacao));
const nome = computed(
  () => store.getters.getCurrentUser?.name?.trim().split(' ')[0] || ''
);
// O que ela já pediu; mudou o que falta, o pedido é outro.
const pedido = ref('');
const pediu = computed(() => pedido.value === dia.value.situacao);
const empresa = computed(() => currentAccount.value?.name || '');

const FALA_DOS_AVISOS = {
  perguntar: 'EM_DIA.FALA',
  ligou: 'EM_DIA.FALA_LIGOU',
  nao: 'EM_DIA.FALA_NAO_LIGOU',
  sem: 'EM_DIA.FALA_SEM_AVISOS',
};
const fala = computed(() => {
  const dados = {
    nome: nome.value,
    quem: dia.value.quem_ajuda || texto('LIBERAR.QUEM_CONVIDOU'),
  };
  switch (dia.value.situacao) {
    case 'esperando':
      return texto('ESPERANDO.FALA', dados);
    case 'sem_canal':
      return texto(pediu.value ? 'LIBERAR.FALA_PEDIU' : 'LIBERAR.FALA', dados);
    case 'sem_whatsapp':
      return texto(
        pediu.value
          ? 'LIBERAR.FALA_SEM_WHATSAPP_PEDIU'
          : 'LIBERAR.FALA_SEM_WHATSAPP',
        dados
      );
    default:
      return texto(FALA_DOS_AVISOS[avisos.value], dados);
  }
});

let relogio = null;
let saiu = false;
const conferir = async () => {
  if (document.hidden) return;
  const novo = await PrimeirosPassosAPI.colega().catch(() => null);
  if (!novo || saiu) return;
  if (novo.situacao === 'fora') {
    emit('depois');
    return;
  }
  const liberaram = semCanal.value && !SEM_CANAL.includes(novo.situacao);
  dia.value = novo;
  // As conversas do canal novo já aparecem quando ela sair daqui.
  if (liberaram) store.dispatch('inboxes/get');
};
const agendar = () => {
  relogio = setTimeout(async () => {
    await conferir();
    if (!saiu) agendar();
  }, INTERVALO);
};

const responder = () =>
  router.push(
    accountScopedRoute('inbox_conversation', {
      conversation_id: dia.value.conversa.id,
    })
  );

useOcuparCantoDaBolinha(computed(() => true));
useTelaComGuia();
onMounted(() => {
  document.addEventListener('visibilitychange', conferir);
  agendar();
});
onBeforeUnmount(() => {
  saiu = true;
  document.removeEventListener('visibilitychange', conferir);
  clearTimeout(relogio);
});
</script>

<template>
  <section
    class="relative h-full w-full min-w-0 flex-1 overflow-hidden bg-n-surface-1"
  >
    <div
      class="flex flex-col max-md:fixed max-md:inset-0 max-md:z-50 max-md:bg-n-surface-1 md:absolute md:inset-0"
    >
      <p
        class="mb-0 flex h-14 shrink-0 items-center gap-2 border-b border-n-weak bg-n-background px-4 text-base font-semibold text-n-slate-12 md:hidden"
      >
        <LogoDaEmpresa
          :nome="empresa"
          class="size-8 rounded-lg text-[0.8125rem]"
        />
        <span class="truncate">{{ empresa }}</span>
      </p>
      <div
        class="flex min-h-0 flex-1 overflow-y-auto px-4 py-6 md:p-8 md:baixa:py-5 max-md:baixa:py-4"
      >
        <div class="m-auto w-full max-w-[50rem] md:baixa:max-w-[57.5rem]">
          <CenaEsperando
            v-if="dia.situacao === 'esperando'"
            :key="dia.conversa.id"
            :conversa="dia.conversa"
            @responder="responder"
            @ver="emit('encerrar')"
          />
          <CenaLiberar
            v-else-if="semCanal"
            :sem-whatsapp="dia.situacao === 'sem_whatsapp'"
            :quem="dia.quem_ajuda"
            :caixa="dia.caixa_id"
            :eu="nome"
            :pediu="pediu"
            @pediu="pedido = dia.situacao"
            @depois="emit('depois')"
          />
          <CenaEmDia
            v-else
            :avisos="avisos"
            @ligar="ligar"
            @ver="emit('encerrar')"
          />
        </div>
      </div>
      <BarraDoGuia :fala="fala" :pode-sozinha="false" sem-campo so-fala>
        <div ref="acaoNoPainel" class="grid empty:hidden md:hidden" />
      </BarraDoGuia>
    </div>
  </section>
</template>
