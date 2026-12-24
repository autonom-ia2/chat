<script setup>
import { computed, onMounted, ref, useId, watch } from 'vue';
import {
  refAutoReset,
  useDocumentVisibility,
  useElementVisibility,
} from '@vueuse/core';
import BotaoDoTopo from '../BotaoDoTopo.vue';
import TopoDoCuidado from '../TopoDoCuidado.vue';
import ConversaDeExemplo from './ConversaDeExemplo.vue';

// Vender na conversa (#4010): uma tela, um campo. O que a dona vende, quem vai responder no Direct, como fica a conversa e um botão, que diz o
// que vai acontecer. Campo vazio não é erro: começa só a responder.
const props = defineProps({
  // Quem vai responder: o nome que o servidor mandou.
  nome: { type: String, required: true },
  // sale.entry: { action: 'poe' | 'cria' | 'usa', name } ou null.
  quemEntra: { type: Object, default: null },
  // Já vende aqui: o botão guarda, e aparece "Parar de vender".
  vende: { type: Boolean, default: false },
  ligado: { type: Boolean, default: false },
  pausado: { type: Boolean, default: false },
  // '', 'indo', 'tentando', 'nao_deu', 'insistindo', 'sem_internet' ou 'mudou'.
  estado: { type: String, default: '' },
  // Com 'nao_deu', o código de por que não começou.
  motivo: { type: String, default: '' },
  indo: { type: Boolean, default: false },
  // A venda chama a dona quando alguém quer comprar; sem o aviso, fica com o WhatsApp da pessoa.
  avisaCompra: { type: Boolean, default: true },
  primeira: { type: Object, default: null },
  // async texto => { status, person, reply, broken_link } ou null, quando outro texto tomou o lugar.
  exemplo: { type: Function, required: true },
  post: { type: Object, default: null },
  nomeDoPost: { type: String, default: '' },
});
const emit = defineEmits([
  'comecar',
  'tentar',
  'cancelar',
  'parar',
  'primeira',
  'viu',
]);
const texto = defineModel({ type: String, default: '' });

const KEY = 'META_ADS_COMMENTS_AI.VENDA.VENDER';
// O que o servidor guarda.
const LIMITE = 2000;
const campoId = useId();
const linkId = useId();
const escrito = computed(() => texto.value.trim());

// O exemplo do texto que está no campo. Mudou o texto, ele sai; volta quando ela sai do campo.
const lido = ref({ texto: '', resposta: null });
const escrevendo = ref(false);
const lerExemplo = async () => {
  const deAgora = escrito.value;
  if (!deAgora || lido.value.texto === deAgora) return;
  lido.value = { texto: deAgora, resposta: null };
  escrevendo.value = true;
  const resposta = await props.exemplo(deAgora);
  // Outro texto tomou o lugar deste: quem manda é a resposta dele.
  if (lido.value.texto !== deAgora) return;
  // Sem resposta, o pedido foi largado: nada fica escrevendo, e o mesmo texto pode ser pedido de novo.
  lido.value = resposta
    ? { texto: deAgora, resposta }
    : { texto: '', resposta: null };
  escrevendo.value = false;
};
onMounted(lerExemplo);
const resposta = computed(() =>
  lido.value.texto === escrito.value ? lido.value.resposta : null
);
const falas = computed(() =>
  resposta.value?.status === 'ready' ? resposta.value : null
);
const esperando = computed(
  () => escrevendo.value && lido.value.texto === escrito.value
);
// Num post que já responde, sem texto não há conversa para mostrar.
const comConversa = computed(() =>
  Boolean(props.primeira || falas.value || esperando.value)
);
const linkRuim = computed(() => Boolean(resposta.value?.broken_link));

const nova = computed(() => props.quemEntra?.action === 'cria');
const noDirect = computed(() =>
  escrito.value &&
  !props.vende &&
  ['poe', 'cria'].includes(props.quemEntra?.action)
    ? `${KEY}.NO_DIRECT.${props.quemEntra.action}`
    : ''
);
const AVISOS = {
  tentando: ['TENTANDO', 'i-lucide-clock'],
  insistindo: ['INSISTINDO', 'i-lucide-clock'],
  sem_internet: ['SEM_INTERNET', 'i-lucide-wifi-off'],
  mudou: ['MUDOU', 'i-lucide-info'],
};
// O próximo passo é o mesmo, tentar de novo. Só a mudança de outra pessoa pede que ela confira antes; quem já vende continua vendendo.
const porQue = computed(() => {
  if (props.vende) return 'MUDANCA';
  return props.motivo === 'care_changed' ? 'MEXERAM' : 'COMECO';
});
const aviso = computed(() => {
  if (props.estado === 'nao_deu')
    return [`NAO_DEU.${porQue.value}`, 'i-lucide-info'];
  if (props.estado === 'tentando' && props.vende)
    return ['TENTANDO_A_MUDANCA', 'i-lucide-clock'];
  return AVISOS[props.estado];
});
const parado = computed(() =>
  ['tentando', 'nao_deu', 'insistindo', 'sem_internet'].includes(props.estado)
);
// O servidor continua sozinho: não há o que tocar, só cancelar. Quem já vende tem "Parar de vender".
const sozinho = computed(() => props.estado === 'tentando');
// "Cancelar" e "Parar de vender" ficam onde estava o botão que ela acabou de tocar, com a letra alinhada ao campo. Só aparecem depois, para
// um segundo toque não desfazer o primeiro.
const SEGUNDO_TOQUE_MS = 2000;
const acabouDeTocar = refAutoReset(false, SEGUNDO_TOQUE_MS);
watch(sozinho, ficou => {
  acabouDeTocar.value = ficou;
});
// O motivo apareceu para ela: com a aba à vista e sem estar abaixo da dobra, onde um texto longo o empurra.
const oMotivo = ref(null);
const aba = useDocumentVisibility();
const naTela = useElementVisibility(oMotivo);
watch(
  () =>
    aba.value === 'visible' &&
    naTela.value &&
    ['nao_deu', 'mudou'].includes(props.estado),
  leu => {
    if (leu) emit('viu');
  },
  { immediate: true }
);
const andando = computed(() => props.estado === 'indo' || props.indo);
const botao = computed(() => {
  if (andando.value) return { chave: props.vende ? 'GUARDANDO' : 'INDO' };
  if (parado.value) return { chave: 'TENTAR', icone: 'i-lucide-refresh-cw' };
  if (props.vende)
    return {
      chave: props.pausado ? 'VOLTAR_A_CUIDAR' : 'GUARDAR',
      icone: 'i-lucide-check',
    };
  // Num post que já responde, sem texto não há o que começar.
  return { chave: escrito.value || props.ligado ? 'VENDER' : 'RESPONDER' };
});
const campo = ref(null);
const tocar = () => {
  if (andando.value) return;
  if (parado.value) emit('tentar');
  else if (!escrito.value && props.ligado && !props.vende) campo.value.focus();
  else emit('comecar', escrito.value);
};
const LINK =
  'min-h-11 border-0 bg-transparent px-2 text-base font-medium text-white/85 [@media(hover:hover)]:hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-white';
</script>

<template>
  <div class="contents">
    <TopoDoCuidado
      data-venda-vender
      :frase="$t(`${KEY}.TITULO`)"
      :post="post"
      :nome="nomeDoPost"
    >
      <div class="grid gap-8 lg:grid-cols-2 lg:items-start">
        <div class="flex min-w-0 flex-col gap-4">
          <div class="flex flex-col gap-2">
            <label :for="campoId" class="text-base leading-6 text-white/80">
              {{
                $t(`${KEY}.${nova ? 'RESPONDE_NOVA' : 'RESPONDE'}`, { nome })
              }}
            </label>
            <textarea
              :id="campoId"
              ref="campo"
              v-model="texto"
              data-venda-texto
              :maxlength="LIMITE"
              :readonly="andando || (sozinho && !vende)"
              :placeholder="$t(`${KEY}.EXEMPLO_DO_CAMPO`)"
              :aria-describedby="linkRuim ? linkId : undefined"
              class="m-0 h-auto min-h-36 w-full resize-none rounded-2xl border-0 bg-white p-4 text-lg leading-7 text-[#1c2024] [field-sizing:content] placeholder:text-[#60646c] focus:outline focus:outline-2 focus:outline-offset-2 focus:outline-white focus:ring-0"
              @blur="lerExemplo"
            />
            <p
              v-if="linkRuim"
              :id="linkId"
              role="status"
              data-venda-link-ruim
              class="-mt-1 mb-0 flex items-start gap-2 text-base font-medium leading-6 text-n-amber-6 dark:text-n-amber-11"
            >
              <span
                class="i-lucide-link-2-off mt-1 size-4 shrink-0"
                aria-hidden="true"
              />
              <span>
                {{
                  $t(`${KEY}.${avisaCompra ? 'LINK' : 'LINK_SEM_AVISO'}`, {
                    nome,
                  })
                }}
              </span>
            </p>
          </div>
          <p
            v-if="aviso"
            ref="oMotivo"
            role="alert"
            :data-venda-aviso="estado"
            class="m-0 flex items-start gap-2 text-base font-medium leading-6 text-n-amber-6 dark:text-n-amber-11"
          >
            <span
              class="mt-1 size-4 shrink-0"
              :class="aviso[1]"
              aria-hidden="true"
            />
            {{ $t(`${KEY}.${aviso[0]}`, { nome }) }}
          </p>
          <p
            v-if="noDirect && !parado"
            data-venda-no-direct
            class="m-0 text-base leading-6 text-white/80"
          >
            {{ $t(noDirect, { nome }) }}
          </p>
          <div class="mt-2 flex flex-col items-center gap-3 sm:flex-row">
            <BotaoDoTopo
              v-if="!sozinho"
              data-venda-comecar
              class="sm:min-w-44"
              :texto="$t(`${KEY}.BOTAO.${botao.chave}`)"
              :icone="botao.icone"
              :indo="andando"
              @click="tocar"
            />
            <button
              v-if="vende"
              type="button"
              data-venda-parar
              :class="[LINK, { 'sm:-ms-2': sozinho, invisible: acabouDeTocar }]"
              @click="!andando && emit('parar')"
            >
              {{ $t(`${KEY}.PARAR`) }}
            </button>
            <button
              v-else-if="sozinho"
              type="button"
              data-venda-cancelar
              class="sm:-ms-2"
              :class="[LINK, { invisible: acabouDeTocar }]"
              @click="!andando && emit('cancelar')"
            >
              {{ $t(`${KEY}.CANCELAR`) }}
            </button>
          </div>
        </div>
        <ConversaDeExemplo
          v-if="comConversa"
          class="hidden rounded-2xl bg-n-solid-1 p-6 lg:flex"
          larga
          :nome="nome"
          :primeira="primeira"
          :exemplo="falas"
          :escrevendo="esperando"
        />
      </div>
    </TopoDoCuidado>
    <ConversaDeExemplo
      v-if="comConversa"
      class="rounded-2xl bg-n-solid-1 p-4 ring-1 ring-inset ring-n-weak lg:hidden"
      :nome="nome"
      :primeira="primeira"
      :exemplo="falas"
      :escrevendo="esperando"
    />
    <div v-if="!ligado" class="flex flex-col items-center lg:flex-row">
      <button
        type="button"
        data-venda-mudar-primeira
        class="inline-flex min-h-11 items-center gap-2 rounded-lg border-0 bg-transparent px-1 text-base font-medium text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="emit('primeira')"
      >
        <span class="i-lucide-pencil size-4" aria-hidden="true" />
        {{ $t(`${KEY}.PRIMEIRA`) }}
      </button>
    </div>
  </div>
</template>
