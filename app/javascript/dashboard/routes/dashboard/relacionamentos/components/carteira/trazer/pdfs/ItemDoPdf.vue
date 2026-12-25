<script setup>
import {
  computed,
  nextTick,
  reactive,
  ref,
  useId,
  useTemplateRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import {
  TIPOS_DE_SEGURO,
  chaveDoTipo,
} from '../../../../carteira/tiposDeSeguro';
import { formatarValor } from '../../../../carteira/formatosDoSeguro';
import CampoDoSeguro from '../../CampoDoSeguro.vue';
import VerPdfEscolhido from '../../VerPdfEscolhido.vue';

// #2899 (E6.4) — um PDF do lote no Conferir. Diz o que aconteceu com ele (não
// é apólice, não deu para ler, deixado de fora, não entrou) e, no PDF lido, o
// que falta para o seguro entrar (a pessoa escreve) e o que foi achado sem
// certeza (o telefone, o e-mail, o valor): só vale se a pessoa disser que é do
// cliente. "Não, não é do cliente" tira o dado do seguro e da ficha.
// "Salvar o que escrevi" está sempre ligado: com campo faltando, marca o campo
// (aria-invalid), diz o que falta e leva o foco ao primeiro.
// #4222 — o que a leitura disse que não é uma apólice pergunta à pessoa: ela diz
// que é e escreve os dados. `arquivo`: o que ela enviou nesta página, para o
// "Ver PDF"; sem ele (a página foi recarregada), o link não aparece.
//   item: { id, posicao, estado, nome, seguradora, numero, faltam, confira }
const props = defineProps({
  item: { type: Object, required: true },
  arquivo: { type: Object, default: null },
  ocupado: { type: Boolean, default: false },
});
const emit = defineEmits(['mudar']);

const { t, locale } = useI18n();
const tp = (chave, valores) =>
  t(`RELACIONAMENTOS_CARTEIRA.PDFS.ITEM.${chave}`, valores);
const tf = chave => t(`RELACIONAMENTOS_CARTEIRA.DE_FORA.${chave}`);
const rotuloDo = campo => tp(`CAMPOS.${campo.toUpperCase()}`);
const avisoDo = campo => tp(`FALTA_CAMPO.${campo.toUpperCase()}`);
// #4255 — o valor sai em reais e a resposta é só "Sim" ou "Não"; o telefone e o
// e-mail continuam perguntando se são do cliente.
const perguntaDo = ({ campo, valor }) =>
  tp(`CONFIRA.${campo.toUpperCase()}`, {
    valor:
      campo === 'valor'
        ? formatarValor(valor, locale.value.replace('_', '-'))
        : valor,
  });
const respostasDo = campo =>
  campo === 'valor' ? ['SIM', 'NAO'] : ['E_DO_CLIENTE', 'NAO_E_DO_CLIENTE'];
const id = useId();
const escritos = reactive({ tipo: '', seguradora: '', termina: '', nome: '' });
const raiz = useTemplateRef('raiz');
// Os campos que a pessoa tentou salvar sem escrever.
const tentados = ref([]);

const lido = computed(() => props.item.estado === 'lido');
const emDuvida = computed(() => props.item.estado === 'recusado');
const opcoesDeTipo = computed(() =>
  TIPOS_DE_SEGURO.map(tipo => ({ value: tipo, label: t(chaveDoTipo(tipo)) }))
);
// Sem nada lido, o nome do arquivo diz qual é.
const titulo = computed(
  () =>
    [props.item.nome, props.item.seguradora, props.item.numero]
      .filter(Boolean)
      .join(' · ') ||
    props.arquivo?.name ||
    ''
);
const vazio = campo => !String(escritos[campo] || '').trim();
// Some da lista no instante em que a pessoa escreve o campo.
const faltando = computed(() => tentados.value.filter(vazio));

const salvar = async () => {
  const vazios = props.item.faltam.filter(vazio);
  if (vazios.length) {
    tentados.value = vazios;
    await nextTick();
    raiz.value?.querySelector(`[id="${id}-${vazios[0]}"]`)?.focus();
    return;
  }
  tentados.value = [];
  const campos = Object.fromEntries(
    props.item.faltam.map(campo => [campo, String(escritos[campo]).trim()])
  );
  emit('mudar', { campos });
};

// Os campos abrem no lugar do botão: o cartão sobe, para caberem com o "Salvar",
// e o foco vai ao primeiro.
const dito = ref(false);
let focarNosCampos = false;
const dizerQueE = () => {
  dito.value = true;
  focarNosCampos = true;
  emit('mudar', { eApolice: true });
};
watch(lido, async agora => {
  if (!agora || !focarNosCampos) return;
  focarNosCampos = false;
  await nextTick();
  raiz.value?.scrollIntoView({ block: 'start' });
  raiz.value
    ?.querySelector(`[id="${id}-${props.item.faltam[0]}"]`)
    ?.focus({ preventScroll: true });
});
</script>

<template>
  <li
    ref="raiz"
    :data-item-do-pdf="item.posicao"
    class="flex flex-col gap-3 p-4 border scroll-mt-4 rounded-2xl sm:p-6 border-n-weak bg-n-solid-1"
  >
    <p class="m-0 text-base font-semibold text-n-slate-12">
      {{ tp('TITULO', { posicao: item.posicao }) }}
      <span v-if="titulo" class="block font-normal break-words text-n-slate-11">
        {{ titulo }}
      </span>
    </p>
    <template v-if="emDuvida">
      <div class="flex flex-col gap-2">
        <p
          data-carteira="estado-do-pdf"
          class="m-0 text-base font-medium text-n-slate-12"
        >
          {{ tp('DUVIDA.TITULO') }}
        </p>
        <p class="m-0 text-base text-n-slate-11">{{ tp('DUVIDA.APOIO') }}</p>
      </div>
      <VerPdfEscolhido :arquivo="arquivo" class="-mt-2" />
      <Button
        slate
        faded
        size="lg"
        type="button"
        class="w-full sm:w-auto sm:self-start"
        data-carteira="e-a-apolice"
        :disabled="ocupado"
        :label="tp('DUVIDA.PREENCHER')"
        @click="dizerQueE"
      />
    </template>
    <p
      v-else-if="!lido"
      data-carteira="estado-do-pdf"
      class="m-0 text-base text-n-slate-11"
    >
      {{ tp(`ESTADO.${item.estado.toUpperCase()}`) }}
    </p>

    <form
      v-if="lido && item.faltam.length"
      class="flex flex-col gap-4"
      @submit.prevent="salvar"
    >
      <p v-if="dito" class="m-0 text-base font-medium text-n-slate-12">
        {{ tp('PREENCHA') }}
      </p>
      <p v-else class="m-0 text-sm text-n-slate-11">{{ tp('FALTAM') }}</p>
      <VerPdfEscolhido :arquivo="arquivo" class="-my-2" />
      <template v-for="campo in item.faltam" :key="campo">
        <div v-if="campo === 'tipo'" class="flex flex-col gap-2">
          <label
            :for="`${id}-${campo}`"
            class="text-sm font-medium text-n-slate-12"
          >
            {{ rotuloDo(campo) }}
          </label>
          <ChoiceSelect
            v-model="escritos.tipo"
            variante="campo"
            :placeholder="tf('ESCOLHA')"
            :options="opcoesDeTipo"
            :aria-label="rotuloDo(campo)"
            :trigger-id="`${id}-${campo}`"
            :invalid="faltando.includes(campo)"
            :described-by="
              faltando.includes(campo) ? `${id}-${campo}-falta` : undefined
            "
          />
          <p
            v-if="faltando.includes(campo)"
            :id="`${id}-${campo}-falta`"
            role="alert"
            data-carteira="falta"
            class="m-0 -mt-1 text-sm text-n-ruby-11"
          >
            {{ avisoDo(campo) }}
          </p>
        </div>
        <CampoDoSeguro
          v-else
          :id="`${id}-${campo}`"
          v-model="escritos[campo]"
          grande
          :type="campo === 'termina' ? 'date' : 'text'"
          maxlength="200"
          :rotulo="rotuloDo(campo)"
          :placeholder="tf('ESCREVA')"
          :falta="faltando.includes(campo) ? avisoDo(campo) : ''"
        />
      </template>
      <Button
        size="lg"
        type="submit"
        class="w-full mt-2 sm:w-auto sm:self-start"
        :disabled="ocupado"
        :label="tp('SALVAR')"
      />
    </form>

    <ul
      v-if="lido && item.confira.length"
      class="flex flex-col gap-3 p-0 m-0 list-none"
    >
      <li
        v-for="dado in item.confira"
        :key="dado.campo"
        :data-confira="dado.campo"
        class="flex flex-col gap-2"
      >
        <p
          :id="`${id}-confira-${dado.campo}`"
          class="m-0 text-base text-n-slate-12"
        >
          {{ perguntaDo(dado) }}
        </p>
        <div
          role="group"
          :aria-labelledby="`${id}-confira-${dado.campo}`"
          class="flex flex-wrap gap-3"
        >
          <Button
            slate
            faded
            size="lg"
            type="button"
            :disabled="ocupado"
            :label="tp(`CONFIRA.${respostasDo(dado.campo)[0]}`)"
            @click="emit('mudar', { confirmar: [dado.campo] })"
          />
          <Button
            slate
            faded
            size="lg"
            type="button"
            :disabled="ocupado"
            :label="tp(`CONFIRA.${respostasDo(dado.campo)[1]}`)"
            @click="emit('mudar', { recusar: [dado.campo] })"
          />
        </div>
      </li>
    </ul>

    <button
      v-if="lido || item.estado === 'fora'"
      type="button"
      :data-carteira="lido ? 'deixar-de-fora' : 'trazer-de-volta'"
      :disabled="ocupado"
      class="self-start p-0 text-sm underline bg-transparent border-0 rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      @click="emit('mudar', { fora: lido })"
    >
      {{ tp(lido ? 'DEIXAR_DE_FORA' : 'TRAZER_DE_VOLTA') }}
    </button>
  </li>
</template>
