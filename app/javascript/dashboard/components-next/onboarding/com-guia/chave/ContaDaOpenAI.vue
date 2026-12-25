<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import AcaoDaCena from '../conectar/AcaoDaCena.vue';
import EsperaDaCena from '../conectar/EsperaDaCena.vue';
import LinkDaCena from '../conectar/LinkDaCena.vue';
import TituloDaCena from '../TituloDaCena.vue';
import CenaPasso from './CenaPasso.vue';
import {
  abrirSite,
  chaveNoTexto,
  MINIMO,
  usePassoDaChave,
} from './usePassoDaChave';

// A conta da OpenAI dela, em três passos (#4087): entrar, pôr crédito e colar a
// chave. O resto é do servidor: ele confere, guarda e liga o agente sozinho.
const props = defineProps({
  agente: { type: String, required: true },
  // A chave já está guardada e ainda não serve: sem_credito | sem_resposta.
  falta: { type: String, default: null },
  // A nossa chave acabou antes da primeira resposta.
  limite: { type: Boolean, default: false },
});
// `pronta`: a chave serve, e o servidor já ligou o agente que esperava por ela.
const emit = defineEmits(['fala', 'pronta', 'depois']);

const { t } = useI18n();
const texto = chave =>
  t(`ONBOARDING_TRAIL.COM_GUIA.CHAVE.${chave}`, { agente: props.agente });
const { accountId } = useAccount();
const { passo, numero, abriu, abrir, ir, seguir, esquecer } = usePassoDaChave(
  accountId.value
);

const COLOU = 500;
const CONFERE = 15 * 1000;
const TENTA_DE_NOVO = 5000;

const pendente = ref(props.falta);
const chave = ref('');
const conferindo = ref(false);
// errada | sem_rede: o que houve com a última que ela colou.
const falhou = ref('');
let daColagem = null;
let relogio = null;
let saiu = false;
let serviu = false;

const cena = computed(() => pendente.value || passo.value);

const receber = situacao => {
  if (situacao === 'certa') {
    // Fica conferindo até a próxima cena entrar.
    serviu = true;
    conferindo.value = true;
    emit('pronta');
    return;
  }
  pendente.value = situacao === 'errada' ? null : situacao;
  if (situacao !== 'errada') return;
  chave.value = '';
  falhou.value = 'errada';
  ir('COLAR', true);
};

const conferir = async () => {
  clearTimeout(daColagem);
  if (conferindo.value || !chave.value.trim()) return;
  const colada = chaveNoTexto(chave.value);
  // Outra coisa copiada, como uma senha, não sai daqui.
  if (!colada) {
    receber('errada');
    return;
  }
  conferindo.value = true;
  falhou.value = '';
  const situacao = await PrimeirosPassosAPI.chave(colada).catch(() => null);
  conferindo.value = false;
  if (saiu) return;
  if (situacao) {
    receber(situacao);
    return;
  }
  // A chave continua no campo: tenta de novo por ela.
  falhou.value = 'sem_rede';
  daColagem = setTimeout(conferir, TENTA_DE_NOVO);
};
watch(chave, agora => {
  clearTimeout(daColagem);
  // Curta demais: ela ainda está digitando.
  if (conferindo.value || agora.trim().length < MINIMO) return;
  falhou.value = '';
  daColagem = setTimeout(conferir, COLOU);
});

// A chave está guardada: confere sozinho até o crédito entrar.
const conferirDeNovo = async () => {
  if (!pendente.value || conferindo.value || document.hidden) return;
  conferindo.value = true;
  const situacao = await PrimeirosPassosAPI.chave().catch(() => null);
  conferindo.value = false;
  // Ela foi colar outra chave no meio da conferência: fica onde está.
  if (!saiu && situacao && (pendente.value || situacao === 'certa'))
    receber(situacao);
};
const agendar = () => {
  relogio = setTimeout(async () => {
    await conferirDeNovo();
    if (!saiu) agendar();
  }, CONFERE);
};
onMounted(() => {
  document.addEventListener('visibilitychange', conferirDeNovo);
  conferirDeNovo();
  agendar();
});
onBeforeUnmount(() => {
  saiu = true;
  if (serviu) esquecer();
  document.removeEventListener('visibilitychange', conferirDeNovo);
  clearTimeout(daColagem);
  clearTimeout(relogio);
});

const fala = computed(() => {
  if (cena.value === 'ENTRAR' && props.limite) return texto('ENTRAR.LIMITE');
  if (cena.value !== 'COLAR') return texto(`${cena.value}.FALA`);
  if (conferindo.value) return texto('COLAR.FALA_CONFERINDO');
  if (falhou.value === 'errada') return texto('COLAR.FALA_ERRADA');
  if (falhou.value === 'sem_rede') return texto('COLAR.FALA_SEM_REDE');
  return texto(props.limite ? 'COLAR.FALA_LIMITE' : 'COLAR.FALA');
});
watch(fala, agora => emit('fala', agora), { immediate: true });

// Em que tela ela está. Em `colar`, quem fala com ela é o campo da chave.
const tela = computed(() =>
  ['ENTRAR', 'CREDITO'].includes(cena.value) && !props.limite
    ? 'chave'
    : 'colar'
);
// O crédito pode ter ido para outra conta: a chave dela também serve.
const outraChave = () => {
  pendente.value = null;
  chave.value = '';
  ir('COLAR', true);
};
// Ela colou no campo do Guia: vale do mesmo jeito.
const colar = colada => {
  if (conferindo.value) return;
  chave.value = colada;
  ir('COLAR', true);
  conferir();
};
defineExpose({ tela, colar });
</script>

<template>
  <div v-if="pendente">
    <TituloDaCena>{{ texto(`${pendente}.TITULO`) }}</TituloDaCena>
    <template v-if="pendente === 'sem_credito'">
      <p class="mb-0 mt-2 text-base text-n-slate-11">
        {{ texto('GUARDADA') }}
      </p>
      <EsperaDaCena class="mt-4" :texto="texto('sem_credito.ESPERA')" />
      <AcaoDaCena>
        <Button
          lg
          class="!rounded-xl font-semibold"
          icon="i-lucide-external-link"
          trailing-icon
          :label="texto('sem_credito.BOTAO')"
          @click="abrirSite('CREDITO')"
        />
      </AcaoDaCena>
    </template>
    <EsperaDaCena v-else class="mt-2" :texto="texto('GUARDADA')" />
    <p class="mb-0 mt-3 flex flex-wrap gap-x-6">
      <LinkDaCena
        v-if="pendente === 'sem_credito'"
        :rotulo="texto('sem_credito.OUTRA')"
        @click="outraChave"
      />
      <LinkDaCena
        :rotulo="texto(pendente === 'sem_credito' ? 'DEPOIS' : 'CONVERSAS')"
        @click="emit('depois')"
      />
    </p>
  </div>
  <CenaPasso
    v-else
    :key="passo"
    v-model:chave="chave"
    :passo="passo"
    :numero="numero"
    :abriu="abriu"
    :conferindo="conferindo"
    :errada="falhou === 'errada'"
    @abrir="abrir"
    @seguir="seguir"
    @conferir="conferir"
    @depois="emit('depois')"
  />
</template>
