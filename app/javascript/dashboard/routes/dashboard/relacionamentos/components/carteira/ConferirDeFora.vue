<script setup>
import { computed, nextTick, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import { SEPARADOR } from '../comum/ponto';
import { doCampoDeData } from '../../carteira/formatosDoSeguro';
import {
  TIPOS_DE_SEGURO,
  chaveDoTipo,
  iconeDoTipo,
} from '../../carteira/tiposDeSeguro';
import { useTextosDoSeguro } from '../../carteira/useTextosDoSeguro';
import CampoDoSeguro from './CampoDoSeguro.vue';

// #4126 — conferir o PDF do seguro de outra corretora em segundos: o que foi
// lido aparece num resumo, com "Corrigir", e só o que ficou em branco abre como
// campo, antes dele. Tudo o que vai ser guardado está escrito aqui. O valor
// achado sem certeza só entra se a pessoa ligar "Está certo".
//   seguro: o estado de carteira/useSeguroDeFora.js
const props = defineProps({
  seguro: { type: Object, required: true },
});

const { t } = useI18n();
const td = (chave, valores) =>
  t(`RELACIONAMENTOS_CARTEIRA.DE_FORA.${chave}`, valores);
const campo = chave => t(`RELACIONAMENTOS_CARTEIRA.CAMPOS.${chave}`);
const textos = useTextosDoSeguro();
const id = useId();
const ids = {
  tipo: `${id}-tipo`,
  seguradora: `${id}-seguradora`,
  termina: `${id}-termina`,
  corretora: `${id}-corretora`,
  valor: `${id}-valor`,
};
const ORDEM = ['tipo', 'seguradora', 'termina', 'corretora'];

const { formulario, falta, naoAchou, confirmados, corrigindo } = props.seguro;

const aberto = nome => corrigindo.value || naoAchou.value.includes(nome);
const temCampo = computed(() => ORDEM.some(aberto));
const lido = nome => (aberto(nome) ? '' : formulario.value[nome]);
const achado = nome =>
  props.seguro.tambem.value.find(item => item.campo === nome);
const escrito = nome => {
  const item = achado(nome);
  return item ? textos.doCampo(nome, item.valor) : '';
};

const tipoLido = computed(() =>
  lido('tipo') ? textos.tipo({ tipo: lido('tipo') }) : ''
);
// "Seguradora Exemplo" em destaque e "Auto · Carro Exemplo" embaixo; sem a
// seguradora, o que houver sobe.
const nomes = computed(() => {
  const doBem = [tipoLido.value, escrito('bem')]
    .filter(Boolean)
    .join(SEPARADOR);
  return [lido('seguradora'), doBem].filter(Boolean);
});
const linhas = computed(() =>
  [
    [
      'TERMINA',
      lido('termina') && textos.dataInteira(doCampoDeData(lido('termina'))),
    ],
    ['COMECA', escrito('comeca')],
    ['CORRETORA', lido('corretora')],
    ['NUMERO', escrito('numero')],
    ['VALOR', achado('valor')?.confira ? '' : escrito('valor')],
  ].filter(([, valor]) => valor)
);
const valorIncerto = computed(() =>
  achado('valor')?.confira ? escrito('valor') : ''
);
const valorCerto = computed(() => confirmados.value.includes('valor'));
const temResumo = computed(() =>
  Boolean(nomes.value.length || linhas.value.length || valorIncerto.value)
);
const podeCorrigir = computed(() => ORDEM.some(nome => !aberto(nome)));
const tituloDosCampos = computed(() =>
  td(corrigindo.value ? 'CORRIJA' : 'NAO_ACHEI_ISTO')
);

const opcoesDeTipo = computed(() =>
  TIPOS_DE_SEGURO.map(tipo => ({ value: tipo, label: t(chaveDoTipo(tipo)) }))
);

const corrigir = async () => {
  corrigindo.value = true;
  await nextTick();
  document.getElementById(ids.tipo)?.focus();
};

defineExpose({
  focarOQueFalta: async () => {
    await nextTick();
    const primeiro = ORDEM.find(nome => falta.value[nome]);
    if (primeiro) document.getElementById(ids[primeiro])?.focus();
  },
});
</script>

<template>
  <div data-carteira="de-fora-lido" class="flex flex-col gap-5">
    <section
      v-if="temCampo"
      data-carteira="de-fora-campos"
      class="flex flex-col gap-3"
    >
      <h3
        data-titulo-da-etapa
        tabindex="-1"
        class="m-0 text-xl font-semibold text-n-slate-12 focus:outline-none"
      >
        {{ tituloDosCampos }}
      </h3>
      <div v-if="aberto('tipo')" class="flex flex-col gap-1.5">
        <label :for="ids.tipo" class="text-sm font-medium text-n-slate-12">
          {{ campo('TIPO') }}
        </label>
        <ChoiceSelect
          variante="campo"
          :model-value="formulario.tipo"
          :trigger-id="ids.tipo"
          :options="opcoesDeTipo"
          :aria-label="campo('TIPO')"
          :placeholder="td('ESCOLHA')"
          :invalid="falta.tipo"
          :described-by="falta.tipo ? `${ids.tipo}-falta` : undefined"
          @update:model-value="seguro.mudar('tipo', $event)"
        />
        <p
          v-if="falta.tipo"
          :id="`${ids.tipo}-falta`"
          role="alert"
          data-carteira="falta"
          class="m-0 text-sm text-n-ruby-11"
        >
          {{ td('FALTA_TIPO') }}
        </p>
      </div>
      <CampoDoSeguro
        v-if="aberto('seguradora')"
        :id="ids.seguradora"
        type="text"
        autocomplete="off"
        :model-value="formulario.seguradora"
        :rotulo="campo('SEGURADORA')"
        :placeholder="td('ESCREVA')"
        :falta="falta.seguradora ? td('FALTA_SEGURADORA') : ''"
        @update:model-value="seguro.mudar('seguradora', $event)"
      />
      <CampoDoSeguro
        v-if="aberto('termina')"
        :id="ids.termina"
        type="date"
        :model-value="formulario.termina"
        :rotulo="td('RESUMO.TERMINA')"
        :falta="falta.termina ? td('FALTA_TERMINA') : ''"
        @update:model-value="seguro.mudar('termina', $event)"
      />
      <CampoDoSeguro
        v-if="aberto('corretora')"
        :id="ids.corretora"
        type="text"
        autocomplete="off"
        :model-value="formulario.corretora"
        :rotulo="td('CORRETORA')"
        :placeholder="td('SE_SOUBER')"
        @update:model-value="seguro.mudar('corretora', $event)"
      />
    </section>

    <section v-if="temResumo" class="flex flex-col gap-2">
      <div class="flex items-center justify-between gap-3">
        <component
          :is="temCampo ? 'h4' : 'h3'"
          :data-titulo-da-etapa="temCampo ? undefined : ''"
          tabindex="-1"
          class="m-0 font-semibold text-n-slate-12 focus:outline-none"
          :class="temCampo ? 'text-base' : 'text-xl'"
        >
          {{ td(corrigindo ? 'TAMBEM' : 'O_QUE_LI') }}
        </component>
        <Button
          v-if="podeCorrigir"
          link
          size="lg"
          class="-my-2 min-h-11"
          data-carteira="de-fora-corrigir"
          :label="td('CORRIGIR')"
          @click="corrigir"
        />
      </div>
      <div
        data-carteira="de-fora-resumo"
        class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
      >
        <div v-if="nomes.length" class="flex items-start gap-3">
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
        <dl v-if="linhas.length" class="flex flex-col gap-1.5 m-0">
          <div
            v-for="[nome, valor] in linhas"
            :key="nome"
            :data-resumo="nome.toLowerCase()"
            class="flex items-baseline justify-between gap-4 text-base leading-6"
          >
            <dt class="shrink-0 text-n-slate-11">
              {{ td(`RESUMO.${nome}`) }}
            </dt>
            <dd class="min-w-0 m-0 break-words text-end text-n-slate-12">
              {{ valor }}
            </dd>
          </div>
        </dl>
        <div
          v-if="valorIncerto"
          data-carteira="confira"
          class="flex items-center justify-between gap-3 pt-3 border-t border-n-weak"
        >
          <p :id="ids.valor" class="flex flex-col min-w-0 m-0">
            <span class="text-base leading-6 text-n-slate-12">
              {{ td('VALOR_E_ESTE', { valor: valorIncerto }) }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ td('CONFIRA') }}
            </span>
          </p>
          <button
            type="button"
            role="switch"
            data-carteira="esta-certo"
            :aria-checked="valorCerto"
            :aria-labelledby="`${ids.valor} ${ids.valor}-certo`"
            class="inline-flex items-center gap-2 px-3 text-sm font-medium border rounded-xl shrink-0 min-h-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            :class="
              valorCerto
                ? 'border-n-blue-9 bg-n-blue-3 text-n-blue-12'
                : 'border-n-weak bg-n-solid-1 text-n-slate-12'
            "
            @click="seguro.trocarConfirmado('valor')"
          >
            <span
              aria-hidden="true"
              class="size-4"
              :class="valorCerto ? 'i-lucide-check-square' : 'i-lucide-square'"
            />
            <span :id="`${ids.valor}-certo`">{{ td('ESTA_CERTO') }}</span>
          </button>
        </div>
      </div>
    </section>

    <Button
      link
      size="lg"
      class="self-start -my-2 min-h-11"
      data-carteira="de-fora-outro-arquivo"
      :label="td('OUTRO_ARQUIVO')"
      @click="seguro.outroArquivo"
    />
  </div>
</template>
