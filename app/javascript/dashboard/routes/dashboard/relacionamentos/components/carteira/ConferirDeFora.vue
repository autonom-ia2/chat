<script setup>
import { computed, nextTick, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import { SEPARADOR } from '../comum/ponto';
import { doCampoDeData, valorDigitado } from '../../carteira/formatosDoSeguro';
import {
  TIPOS_DE_SEGURO,
  chaveDoTipo,
  iconeDoTipo,
} from '../../carteira/tiposDeSeguro';
import { TEXTO_MAXIMO } from '../../carteira/useSeguroDeFora';
import { useTextosDoSeguro } from '../../carteira/useTextosDoSeguro';
import CampoDoSeguro from './CampoDoSeguro.vue';

// #4126 — conferir o PDF do seguro de outra corretora em segundos: o que foi
// lido aparece num resumo, com "Corrigir", e só o obrigatório que ficou em
// branco abre como campo, antes dele. O que está escrito aqui é o que vai ser
// guardado. O valor achado sem certeza só entra se a pessoa marcar. "Corrigir"
// troca o resumo pelos campos; o "Pronto" do rodapé volta ao resumo. Enquanto
// guarda, nada muda aqui: o que vai é o que estava na tela no toque.
//   seguro: o estado de carteira/useSeguroDeFora.js
const props = defineProps({
  seguro: { type: Object, required: true },
});

const { t } = useI18n();
const td = (chave, valores) =>
  t(`RELACIONAMENTOS_CARTEIRA.DE_FORA.${chave}`, valores);
const rotulo = chave => t(`RELACIONAMENTOS_CARTEIRA.CAMPOS.${chave}`);
const textos = useTextosDoSeguro();
const id = useId();
// Na ordem da tela: o foco vai ao primeiro que falta.
const CAMPOS = [
  'tipo',
  'seguradora',
  'termina',
  'corretora',
  'numero',
  'comeca',
  'valor',
  'bem',
];
const ids = Object.fromEntries(CAMPOS.map(nome => [nome, `${id}-${nome}`]));

const {
  formulario,
  falta,
  naoAchou,
  valorIncerto,
  valorCerto,
  comecaCabe,
  corrigindo,
  guardando,
  relendo,
} = props.seguro;

// A corretora que o PDF não trouxe só abre se a pessoa quiser escrever.
const escrevendoCorretora = ref(false);
const vendoOResto = ref(false);

const aberto = nome => corrigindo.value || naoAchou.value.includes(nome);
const temCampo = computed(() => corrigindo.value || naoAchou.value.length > 0);
const lido = nome => (aberto(nome) ? '' : formulario.value[nome]);
const dia = texto => textos.dataInteira(doCampoDeData(texto));

const tipoLido = computed(() =>
  lido('tipo') ? textos.tipo({ tipo: lido('tipo') }) : ''
);
// "Seguradora Exemplo" em destaque e "Auto · Carro Exemplo" embaixo; sem a
// seguradora, o que houver sobe.
const nomes = computed(() => {
  const doBem = [tipoLido.value, lido('bem')].filter(Boolean).join(SEPARADOR);
  return [lido('seguradora'), doBem].filter(Boolean);
});
const lidas = computed(() => ({
  TERMINA: lido('termina') && dia(lido('termina')),
  COMECA: comecaCabe.value && lido('comeca') && dia(lido('comeca')),
  CORRETORA: lido('corretora'),
  NUMERO: lido('numero'),
  VALOR: lido('valor') && textos.valor(valorDigitado(lido('valor'))),
}));
const temResumo = computed(
  () =>
    !corrigindo.value &&
    Boolean(nomes.value.length || Object.values(lidas.value).some(Boolean))
);
const linhas = computed(() =>
  Object.entries(lidas.value).filter(
    ([nome, valor]) => valor || nome === 'CORRETORA'
  )
);
const tituloDosCampos = computed(() => {
  if (corrigindo.value) return td('CORRIJA');
  return td(temResumo.value ? 'SO_FALTA_ISTO' : 'PREENCHA');
});

const opcoesDeTipo = computed(() =>
  TIPOS_DE_SEGURO.map(tipo => ({ value: tipo, label: t(chaveDoTipo(tipo)) }))
);
const mudar = (nome, valor) => props.seguro.mudar(nome, valor);

const focar = async nome => {
  await nextTick();
  document.getElementById(ids[nome])?.focus();
};
const corrigir = () => {
  corrigindo.value = true;
  escrevendoCorretora.value = false;
  vendoOResto.value = false;
  focar('tipo');
};
const escreverCorretora = () => {
  escrevendoCorretora.value = true;
  focar('corretora');
};
const verOResto = () => {
  vendoOResto.value = true;
  focar('numero');
};

defineExpose({
  focarOQueFalta: () => {
    // Abre o resto e o deixa aberto: a falta some já na primeira tecla.
    if (falta.value.comeca || falta.value.valor) vendoOResto.value = true;
    const primeiro = CAMPOS.find(nome => falta.value[nome]);
    if (primeiro) focar(primeiro);
  },
});
</script>

<template>
  <div data-carteira="de-fora-lido" class="flex flex-col gap-6">
    <section
      v-if="temCampo"
      data-carteira="de-fora-campos"
      :inert="guardando !== null"
      class="flex flex-col gap-4"
    >
      <h3
        data-titulo-da-etapa
        tabindex="-1"
        class="m-0 text-xl font-semibold text-n-slate-12 focus:outline-none"
      >
        {{ tituloDosCampos }}
      </h3>
      <div v-if="aberto('tipo')" class="flex flex-col gap-2">
        <label :for="ids.tipo" class="text-sm font-medium text-n-slate-12">
          {{ rotulo('TIPO') }}
        </label>
        <ChoiceSelect
          variante="campo"
          :model-value="formulario.tipo"
          :trigger-id="ids.tipo"
          :options="opcoesDeTipo"
          :aria-label="rotulo('TIPO')"
          :placeholder="td('ESCOLHA')"
          :invalid="falta.tipo"
          :described-by="falta.tipo ? `${ids.tipo}-falta` : undefined"
          @update:model-value="mudar('tipo', $event)"
        />
        <p
          v-if="falta.tipo"
          :id="`${ids.tipo}-falta`"
          role="alert"
          data-carteira="falta"
          class="m-0 -mt-1 text-sm text-n-ruby-11"
        >
          {{ td('FALTA_TIPO') }}
        </p>
      </div>
      <CampoDoSeguro
        v-if="aberto('seguradora')"
        :id="ids.seguradora"
        grande
        type="text"
        autocomplete="off"
        :maxlength="TEXTO_MAXIMO"
        :model-value="formulario.seguradora"
        :rotulo="rotulo('SEGURADORA')"
        :placeholder="td('ESCREVA')"
        :falta="falta.seguradora ? td('FALTA_SEGURADORA') : ''"
        @update:model-value="mudar('seguradora', $event)"
      />
      <CampoDoSeguro
        v-if="aberto('termina')"
        :id="ids.termina"
        grande
        type="date"
        :model-value="formulario.termina"
        :rotulo="td('RESUMO.TERMINA')"
        :falta="falta.termina ? td('FALTA_TERMINA') : ''"
        @update:model-value="mudar('termina', $event)"
      />
      <CampoDoSeguro
        v-if="corrigindo || (!temResumo && escrevendoCorretora)"
        :id="ids.corretora"
        grande
        type="text"
        autocomplete="off"
        :maxlength="TEXTO_MAXIMO"
        :model-value="formulario.corretora"
        :rotulo="td('RESUMO.CORRETORA')"
        :placeholder="td('SE_SOUBER')"
        @update:model-value="mudar('corretora', $event)"
      />
      <Button
        v-else-if="!temResumo"
        link
        size="lg"
        class="self-start -my-2 min-h-11"
        data-carteira="escrever-corretora"
        :label="td('ESCREVER_CORRETORA')"
        @click="escreverCorretora"
      />
      <template v-if="corrigindo && vendoOResto">
        <CampoDoSeguro
          :id="ids.numero"
          grande
          type="text"
          autocomplete="off"
          :maxlength="TEXTO_MAXIMO"
          :model-value="formulario.numero"
          :rotulo="td('RESUMO.NUMERO')"
          :placeholder="td('SE_SOUBER')"
          @update:model-value="mudar('numero', $event)"
        />
        <CampoDoSeguro
          :id="ids.comeca"
          grande
          type="date"
          :model-value="formulario.comeca"
          :rotulo="td('RESUMO.COMECA')"
          :falta="falta.comeca ? td('COMECA_DEPOIS') : ''"
          @update:model-value="mudar('comeca', $event)"
        />
        <CampoDoSeguro
          :id="ids.valor"
          grande
          type="text"
          inputmode="decimal"
          autocomplete="off"
          :model-value="formulario.valor"
          :rotulo="td('RESUMO.VALOR')"
          :placeholder="td('SE_SOUBER')"
          :falta="falta.valor ? td('VALOR_ESTRANHO') : ''"
          @update:model-value="mudar('valor', $event)"
        />
        <CampoDoSeguro
          :id="ids.bem"
          grande
          type="text"
          autocomplete="off"
          :maxlength="TEXTO_MAXIMO"
          :model-value="formulario.bem"
          :rotulo="rotulo('BEM')"
          :placeholder="td('SE_SOUBER')"
          @update:model-value="mudar('bem', $event)"
        />
      </template>
      <Button
        v-else-if="corrigindo"
        link
        size="lg"
        class="self-start -my-2 min-h-11"
        data-carteira="corrigir-o-resto"
        :label="td('CORRIGIR_O_RESTO')"
        @click="verOResto"
      />
    </section>

    <section
      v-if="temResumo"
      :inert="guardando !== null"
      class="flex flex-col gap-2"
    >
      <div class="flex items-center justify-between gap-3">
        <component
          :is="temCampo ? 'h4' : 'h3'"
          :data-titulo-da-etapa="temCampo ? undefined : ''"
          tabindex="-1"
          class="m-0 font-semibold text-n-slate-12 focus:outline-none"
          :class="temCampo ? 'text-base' : 'text-xl'"
        >
          {{ td('O_QUE_LI') }}
        </component>
        <Button
          v-if="guardando === null"
          link
          size="lg"
          class="-my-2 min-h-11"
          data-carteira="de-fora-corrigir"
          :label="td('CORRIGIR_O_LIDO')"
          @click="corrigir"
        />
      </div>
      <div
        data-carteira="de-fora-resumo"
        class="flex flex-col gap-4 p-4 border sm:p-6 rounded-xl border-n-weak"
      >
        <div v-if="nomes.length" class="flex items-start gap-2">
          <span
            aria-hidden="true"
            class="mt-0.5 size-5 shrink-0 text-n-blue-11"
            :class="iconeDoTipo(formulario.tipo)"
          />
          <p class="flex flex-col min-w-0 m-0">
            <span
              class="text-base font-semibold leading-6 break-words text-n-slate-12"
            >
              {{ nomes[0] }}
            </span>
            <span
              v-if="nomes[1]"
              class="text-base leading-6 break-words text-n-slate-11"
            >
              {{ nomes[1] }}
            </span>
          </p>
        </div>
        <ul class="flex flex-col gap-2 p-0 m-0 list-none">
          <li
            v-for="[nome, valor] in linhas"
            :key="nome"
            :data-resumo="nome.toLowerCase()"
            class="flex flex-col gap-2"
          >
            <CampoDoSeguro
              v-if="nome === 'CORRETORA' && escrevendoCorretora"
              :id="ids.corretora"
              grande
              type="text"
              autocomplete="off"
              :maxlength="TEXTO_MAXIMO"
              :model-value="formulario.corretora"
              :rotulo="td('RESUMO.CORRETORA')"
              :placeholder="td('SE_SOUBER')"
              @update:model-value="mudar('corretora', $event)"
            />
            <div
              v-else
              class="flex items-baseline justify-between gap-4 text-base leading-6"
            >
              <span class="shrink-0 text-n-slate-11">
                {{ td(`RESUMO.${nome}`) }}
              </span>
              <span
                v-if="valor"
                class="min-w-0 break-words text-end text-n-slate-12"
              >
                {{ valor }}
              </span>
              <Button
                v-else
                link
                size="lg"
                class="-my-2.5 min-h-11"
                data-carteira="escrever-corretora"
                :aria-label="td('ESCREVER_CORRETORA')"
                :label="td('ESCREVER')"
                @click="escreverCorretora"
              />
            </div>
            <button
              v-if="nome === 'VALOR' && valorIncerto"
              type="button"
              role="checkbox"
              data-carteira="esta-certo"
              :aria-checked="valorCerto"
              class="flex items-center w-full gap-2 px-3 py-2 text-base font-medium outline outline-1 -outline-offset-1 rounded-xl text-start min-h-11 focus-visible:outline-2 focus-visible:outline-n-brand"
              :class="
                valorCerto
                  ? 'outline-n-blue-9 bg-n-blue-3 text-n-blue-12'
                  : 'outline-n-slate-7 bg-n-solid-1 text-n-slate-12'
              "
              @click="seguro.trocarValorCerto"
            >
              <span
                aria-hidden="true"
                class="size-5 shrink-0"
                :class="
                  valorCerto ? 'i-lucide-check-square' : 'i-lucide-square'
                "
              />
              {{ td('VALOR_CERTO') }}
            </button>
          </li>
        </ul>
      </div>
    </section>

    <Button
      v-if="!corrigindo && (guardando === null || relendo)"
      link
      size="lg"
      class="self-start -my-2 min-h-11"
      data-carteira="de-fora-outro-arquivo"
      :label="td('OUTRO_ARQUIVO')"
      @click="seguro.outroArquivo"
    />
  </div>
</template>
