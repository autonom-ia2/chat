<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { privadoLongoDemais } from 'dashboard/helper/privadoDoInstagram';
import BotaoDaJanela from './BotaoDaJanela.vue';
import JanelaDaTela from './JanelaDaTela.vue';
import { CAMPO_DA_JANELA } from './campoDaJanela';
import { SO_SEGUIDOR, vaiSemMaterial } from './caminhoDoPrivado';

// "Mandar no privado" (#3489, #4059): a dona vê a mensagem como a pessoa a recebe antes de mandar, para uma ou para várias (#4039). Quem
// pediu o material e o cuidado está sem ele: a janela pede o arquivo ou o link antes. "Continuar sem ele" abre um campo vazio: a mensagem do
// cuidado promete o material, e a que vai sem ele quem escreve é a dona.
// No "só para quem me segue", a primeira mensagem é o convite com o botão.
const props = defineProps({
  // O Painel do servidor.
  data: { type: Object, required: true },
  // O comentário que vai receber; com `pessoas`, o de uma delas (a rede e a caixa são as mesmas).
  item: { type: Object, required: true },
  nome: { type: String, required: true },
  pessoas: { type: Number, default: 0 },
  // Pediu o material, e o cuidado não tem arquivo nem link.
  faltaOMaterial: { type: Boolean, default: false },
  // O envio falhou, ela mudou o texto e fechou: a janela reabre no campo, com o que ela escreveu por último.
  retomarOTexto: { type: Boolean, default: false },
  // Quem responde, para dizer quem troca as palavras.
  agente: { type: Object, required: true },
  indo: { type: Boolean, default: false },
  erro: { type: Boolean, default: false },
});
// mandar: com o texto, quando a dona escreveu a mensagem que vai sem o material.
const emit = defineEmits(['fechar', 'colocar', 'mandar']);
// O que a dona escreveu para ir sem o material: fechar a janela não perde.
const texto = defineModel({ type: String, default: '' });

const KEY = 'META_ADS_COMMENTS_AI.MANDAR';
const { t } = useI18n();
const semEle = ref(props.retomarOTexto);
const falta = computed(() => props.faltaOMaterial && !semEle.value);
// Guardada a mensagem dela, o cuidado já não pede o material: a janela continua no campo até o envio acabar.
const escreve = semEle;
const campo = ref(null);
const tocouVazio = ref(false);
watch(texto, () => {
  tocouVazio.value = false;
});
const problema = computed(() => {
  if (privadoLongoDemais(texto.value.trim()))
    return t('META_ADS_COMMENTS_AI.DONO.WHAT.TOO_LONG');
  return tocouVazio.value ? t(`${KEY}.VAZIO`) : '';
});
const continuarSemEle = async () => {
  semEle.value = true;
  await nextTick();
  campo.value?.focus();
};
onMounted(() => campo.value?.focus());
// Outra pessoa guardou outra mensagem enquanto a janela estava fechada: a releitura chega depois de abrir, e vale a dela, não o texto antigo.
const aoReabrir = props.retomarOTexto ? texto.value : null;
watch(
  () => props.data.message,
  () => {
    if (!props.indo && texto.value === aoReabrir) semEle.value = false;
  }
);
const seguidor = computed(() => props.data.delivery === SO_SEGUIDOR);
const mensagem = computed(() =>
  seguidor.value ? props.data.path_texts?.opening : props.data.message
);
// Na primeira mensagem do comentário, o arquivo chega sempre num botão.
const botoes = computed(() => {
  if (seguidor.value)
    return [{ texto: props.data.path_texts?.opening_button }].filter(
      botao => botao.texto
    );
  return [
    props.data.file && {
      texto: t('META_ADS_COMMENTS_AI.ARQUIVO.OPEN'),
      icone: 'i-lucide-paperclip',
    },
    props.data.button && { texto: props.data.button.title },
  ].filter(Boolean);
});
const nota = computed(() => {
  if (seguidor.value)
    return t(`${KEY}.${vaiSemMaterial(props.data) ? 'SEGUE_SEM' : 'SEGUE'}`);
  return props.data.writes ? t(`${KEY}.TROCA`, props.agente) : '';
});
const frase = computed(() => props.data.phrases?.[0]);
const variaAFrase = computed(
  () => props.data.writes || props.data.phrases?.length > 1
);
const caixa = computed(
  () =>
    (props.data.responders || []).find(
      rede => rede.network === props.item.network
    )?.caixa
);
const contado = chave =>
  props.pessoas
    ? t(`${KEY}.${chave}_TODOS`, { count: props.pessoas }, props.pessoas)
    : t(`${KEY}.${chave}`, { nome: props.nome });
const chamada = computed(() => {
  if (!escreve.value) return contado('RECEBE');
  return contado(seguidor.value ? 'ESCREVA_SEGUE' : 'ESCREVA');
});
const rotulo = computed(() =>
  props.erro ? t(`${KEY}.DE_NOVO`) : contado('BOTAO')
);
const mandar = () => {
  if (props.indo) return;
  if (!escreve.value) {
    emit('mandar');
    return;
  }
  tocouVazio.value = !texto.value.trim();
  if (!problema.value) {
    emit('mandar', texto.value.trim());
    return;
  }
  campo.value.focus();
};
</script>

<template>
  <JanelaDaTela
    v-if="falta"
    key="falta"
    :titulo="$t(`${KEY}.FALTA.TITULO`)"
    data-ia-mandar="falta"
    @fechar="emit('fechar')"
  >
    <p class="m-0 text-lg leading-7 text-n-slate-12">
      {{ contado('FALTA.TEXTO') }}
    </p>
    <template #pe>
      <BotaoDaJanela
        :texto="$t(`${KEY}.FALTA.COLOCAR`)"
        icone="i-lucide-paperclip"
        data-ia-mandar-colocar
        @click="emit('colocar')"
      />
      <button
        type="button"
        data-ia-mandar-sem-ele
        class="-mb-2 min-h-11 self-center rounded-lg border-0 bg-transparent px-2 text-base font-medium text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="continuarSemEle"
      >
        {{ $t(`${KEY}.FALTA.SEM_ELE`) }}
      </button>
    </template>
  </JanelaDaTela>
  <JanelaDaTela
    v-else
    key="mensagem"
    :titulo="$t(`${KEY}.TITULO`)"
    :data-ia-mandar="escreve ? 'escrever' : 'mensagem'"
    @fechar="emit('fechar')"
  >
    <p class="m-0 break-words text-base leading-6 text-n-slate-12">
      {{ chamada }}
    </p>
    <div v-if="escreve" class="flex flex-col gap-1">
      <textarea
        ref="campo"
        v-model="texto"
        data-ia-mandar-campo
        :readonly="indo"
        :aria-label="$t(`${KEY}.CAMPO`)"
        :aria-describedby="problema ? 'mandar-no-privado-problema' : undefined"
        :aria-invalid="problema ? 'true' : undefined"
        :placeholder="$t(`${KEY}.EXEMPLO`)"
        class="max-h-44 min-h-24"
        :class="CAMPO_DA_JANELA"
      />
      <p
        v-if="problema"
        id="mandar-no-privado-problema"
        role="alert"
        data-ia-mandar-problema
        class="m-0 text-base font-medium leading-6 text-n-amber-12"
      >
        {{ problema }}
      </p>
    </div>
    <div
      v-else
      class="flex flex-col gap-3 rounded-2xl bg-n-alpha-1 p-4 ring-1 ring-inset ring-n-weak"
    >
      <p
        v-if="caixa"
        class="m-0 text-base font-semibold leading-6 text-n-slate-12"
      >
        {{ caixa }}
      </p>
      <div
        data-ia-mandar-mensagem
        class="flex flex-col gap-2 rounded-2xl bg-n-alpha-2 p-2"
      >
        <p
          class="m-0 whitespace-pre-line break-words px-2 pt-1 text-base leading-6 text-n-slate-12"
          :class="!botoes.length && 'pb-1'"
        >
          {{ mensagem }}
        </p>
        <span
          v-for="botao in botoes"
          :key="botao.texto"
          class="flex min-h-11 items-center justify-center gap-2 rounded-xl bg-n-solid-1 px-4 text-center text-base font-medium text-n-slate-12"
        >
          <span
            v-if="botao.icone"
            class="size-4 shrink-0"
            :class="botao.icone"
            aria-hidden="true"
          />
          {{ botao.texto }}
        </span>
      </div>
      <p v-if="nota" class="m-0 text-sm leading-5 text-n-slate-11">
        {{ nota }}
      </p>
    </div>
    <p v-if="frase" class="m-0 text-base leading-6 text-n-slate-12">
      {{
        $t(`${KEY}.${variaAFrase ? 'NO_COMENTARIO_VARIA' : 'NO_COMENTARIO'}`, {
          frase,
        })
      }}
    </p>
    <p
      v-if="erro"
      role="alert"
      data-ia-mandar-erro
      class="m-0 flex items-start gap-2 text-base font-medium leading-6 text-n-amber-12"
    >
      <span
        class="i-lucide-circle-alert mt-1 size-4 shrink-0"
        aria-hidden="true"
      />
      {{ $t(`${KEY}.ERRO`) }}
    </p>
    <p v-else class="m-0 text-sm leading-5 text-n-slate-11">
      {{ $t(`${KEY}.SEM_VOLTA`) }}
    </p>
    <template #pe>
      <BotaoDaJanela
        :texto="rotulo"
        :icone="erro ? 'i-lucide-refresh-cw' : 'i-lucide-send'"
        :indo="indo"
        data-ia-mandar-confirmar
        @click="mandar"
      />
    </template>
  </JanelaDaTela>
</template>
