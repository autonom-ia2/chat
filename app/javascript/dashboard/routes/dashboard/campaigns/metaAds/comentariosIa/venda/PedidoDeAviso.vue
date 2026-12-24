<script setup>
import { computed, nextTick, onMounted, ref } from 'vue';
import CampoDeTelefone from 'dashboard/components-next/conversa-canal/mais/CampoDeTelefone.vue';
import BotaoDoTopo from '../BotaoDoTopo.vue';
import TopoDoCuidado from '../TopoDoCuidado.vue';

// Vender na conversa (#4010): onde a dona é avisada quando alguém quer comprar. A tela mostra um caminho só, o que toca de verdade: no
// celular, um toque; no computador ou no iPhone, o WhatsApp. Recusou a pergunta do navegador, vai para o WhatsApp.
const props = defineProps({
  nome: { type: String, required: true },
  // O useAvisosDaVenda, já aberto (reactive).
  avisos: { type: Object, required: true },
  post: { type: Object, default: null },
  nomeDoPost: { type: String, default: '' },
  // Aberto de "Quando Ana te avisa": ela veio trocar onde, e não falta nada.
  mudando: { type: Boolean, default: false },
});
// 'AVISA_NO_CELULAR', 'AVISA_NO_COMPUTADOR', 'AVISA_NO_WHATSAPP' ou 'SEM_OUTRO': o que a linha verde diz.
const emit = defineEmits(['pronto']);

const KEY = 'META_ADS_COMMENTS_AI.VENDA';
const noTelefone = ref(props.avisos.comecaPeloTelefone);
const perguntando = ref(false);
const recusou = ref(false);
const telefone = ref(props.avisos.avisos?.phone || '');
// '', 'CONFIRA', 'DA_EMPRESA' ou 'NAO_GUARDOU'.
const erro = ref('');
const onde = computed(() => (props.avisos.celular ? 'CELULAR' : 'COMPUTADOR'));

const alto = computed(() => {
  if (perguntando.value) return `PERGUNTANDO_${onde.value}`;
  if (props.mudando && noTelefone.value) return '';
  if (noTelefone.value) return 'FALTA_ONDE';
  return props.avisos.celular ? 'FALTA_UM_TOQUE' : 'NO_COMPUTADOR';
});
const raiz = ref(null);
const focarONumero = async () => {
  await nextTick();
  raiz.value?.querySelector('input[type="tel"]')?.focus();
};
onMounted(() => {
  if (noTelefone.value && !props.avisos.celular) focarONumero();
});

const semOutro = async () => {
  erro.value = '';
  if (await props.avisos.guardar({ no_phone: true }))
    erro.value = 'NAO_GUARDOU';
  else emit('pronto', 'SEM_OUTRO');
};
const noAparelho = async () => {
  if (props.avisos.guardando) return;
  noTelefone.value = false;
  perguntando.value = true;
  const valeu = await props.avisos.noAparelho();
  perguntando.value = false;
  if (valeu) {
    emit('pronto', `AVISA_NO_${onde.value}`);
    return;
  }
  recusou.value = true;
  if (!props.avisos.avisos?.whatsapp) {
    // Sem por onde avisar: quem quiser comprar deixa o WhatsApp, e a dona vê em Seus posts. O número que ela já deu fica.
    if (props.avisos.avisos?.phone) emit('pronto', 'SEM_OUTRO');
    else await semOutro();
    return;
  }
  noTelefone.value = true;
  focarONumero();
};
const ERROS = { invalid_phone: 'CONFIRA', company_number: 'DA_EMPRESA' };
const guardarONumero = async () => {
  if (props.avisos.guardando) return;
  erro.value = '';
  if (!telefone.value) {
    erro.value = 'CONFIRA';
    focarONumero();
    return;
  }
  const falha = await props.avisos.guardar({ phone: telefone.value });
  if (!falha) {
    emit('pronto', 'AVISA_NO_WHATSAPP');
    return;
  }
  erro.value = ERROS[falha] || 'NAO_GUARDOU';
  // O número recusado sai do campo, e o cursor já fica nele.
  if (falha === 'company_number') telefone.value = '';
  focarONumero();
};
const LINK =
  '-mt-1 min-h-11 border-0 bg-transparent px-2 text-base font-medium text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11';
</script>

<template>
  <div ref="raiz" class="contents">
    <TopoDoCuidado
      data-venda-pedido-de-aviso
      :frase="
        $t(`${KEY}.${mudando ? 'AVISOS.TITULO' : 'ALTO.CUIDANDO'}`, { nome })
      "
      :apoio="alto && $t(`${KEY}.ALTO.${alto}`, { nome })"
      :post="post"
      :nome="nomeDoPost"
    >
      <form
        v-if="noTelefone"
        novalidate
        class="flex max-w-xl flex-col gap-4 rounded-2xl bg-n-solid-1 p-4 text-n-slate-12 sm:p-6"
        @submit.prevent="guardarONumero"
      >
        <CampoDeTelefone
          v-model="telefone"
          alto
          :label="$t(`${KEY}.AVISO.CAMPO`)"
          :rotulo-do-pais="$t(`${KEY}.AVISO.PAIS`)"
          :erro-descrito-por="erro ? 'venda-aviso-erro' : ''"
        />
        <p
          v-if="erro"
          id="venda-aviso-erro"
          role="status"
          :data-venda-aviso-erro="erro"
          class="-mt-3 mb-0 text-base font-medium leading-6 text-n-amber-12"
        >
          {{ $t(`${KEY}.AVISO.${erro}`) }}
        </p>
        <button
          type="submit"
          data-venda-me-avisar
          :aria-busy="avisos.guardando ? 'true' : undefined"
          class="mt-2 inline-flex min-h-14 w-full items-center justify-center gap-2 rounded-xl border-0 bg-n-blue-10 px-6 text-lg font-semibold text-white focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        >
          {{ $t(`${KEY}.AVISO.BOTAO`) }}
          <span
            class="size-5"
            :class="
              avisos.guardando
                ? 'i-lucide-loader-circle motion-safe:animate-spin'
                : 'i-lucide-bell-ring'
            "
            aria-hidden="true"
          />
        </button>
        <button
          v-if="erro === 'DA_EMPRESA'"
          type="button"
          data-venda-sem-outro
          :class="LINK"
          @click="semOutro"
        >
          {{ $t(`${KEY}.AVISO.SEM_OUTRO`) }}
        </button>
        <button
          v-else-if="!avisos.celular && avisos.podeNoAparelho && !recusou"
          type="button"
          data-venda-prefiro-aqui
          :class="LINK"
          @click="noAparelho"
        >
          {{ $t(`${KEY}.AVISO.PREFIRO_AQUI`) }}
        </button>
      </form>
      <div v-else class="flex flex-col items-center gap-3 sm:flex-row">
        <BotaoDoTopo
          data-venda-avisar-aqui
          :texto="$t(`${KEY}.AVISO.NO_${onde}`)"
          icone="i-lucide-bell-ring"
          :indo="perguntando || avisos.guardando"
          @click="noAparelho"
        />
        <p
          v-if="erro"
          role="status"
          class="m-0 text-base font-medium leading-6 text-n-amber-6 dark:text-n-amber-11"
        >
          {{ $t(`${KEY}.AVISO.${erro}`) }}
        </p>
      </div>
    </TopoDoCuidado>
  </div>
</template>
