<script setup>
import { computed, nextTick, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import EsqueletoDeLista from '../comum/EsqueletoDeLista.vue';
import GavetaLateral from '../ficha/GavetaLateral.vue';
import {
  PASSOS_DE_FORA as PASSOS,
  useSeguroDeFora,
} from '../../carteira/useSeguroDeFora';
import { useLeituraDemorada } from '../../carteira/useLeituraDemorada';
import { useSoltarNaGaveta } from '../../carteira/useSoltarNaGaveta';
import { useTextosDoSeguro } from '../../carteira/useTextosDoSeguro';
import ConferirDeFora from './ConferirDeFora.vue';
import EscolherPdf from './EscolherPdf.vue';
import LembreteDeFora from './LembreteDeFora.vue';
import SoltarPdf from './SoltarPdf.vue';
import VerPdfEscolhido from './VerPdfEscolhido.vue';

// #2899 (E6.5) — "Seguro de outra corretora": guardar quando termina o seguro
// que a pessoa tem em outro lugar, para chamar na hora certa. Uma coisa de cada
// vez: qual PDF, o que eu li (ConferirDeFora.vue) e, no rodapé, se a pessoa quer
// o lembrete (LembreteDeFora.vue): a resposta já guarda. Corrigindo, o rodapé só
// tem "Pronto". A cada etapa nova o foco vai ao título dela. Fechar no meio não
// perde a leitura: reabrir continua dela.
//
// #4066 — com muitos PDFs na conversa, a lista mostra os primeiros, e o botão de escolher do aparelho fica no rodapé,
// sempre à vista. Um PDF solto em qualquer ponto também vale. O erro novo leva o foco à frase dele.
// #4222 — a leitura em dúvida se o PDF é uma apólice pergunta, com "Ver PDF", que continua à vista enquanto a pessoa escreve.
const props = defineProps({
  aberta: { type: Boolean, default: false },
  pessoaId: { type: Number, required: true },
  fonte: { type: Object, required: true },
  // O primeiro nome de quem é o seguro, para as perguntas.
  nome: { type: String, default: '' },
});
const emit = defineEmits(['fechar', 'guardado']);

const { t } = useI18n();
const td = (chave, valores) =>
  t(`RELACIONAMENTOS_CARTEIRA.DE_FORA.${chave}`, valores);
const textos = useTextosDoSeguro();
const id = useId();
const raiz = ref(null);
const conferir = ref(null);
const CINZA = 'bg-n-slate-3 dark:bg-n-slate-5';
const PRIMEIROS = 3;
// O máximo que o servidor manda (Carteira::DeFora::Arquivos::TETO): aí não dá para dizer quantos há.
const LISTA_CHEIA = 20;

const seguro = useSeguroDeFora({
  fonte: props.fonte,
  pessoaId: () => props.pessoaId,
});
const { passo, arquivos, corrigindo } = seguro;
const todos = ref(false);

const demorando = useLeituraDemorada(() => passo.value === PASSOS.LENDO);
const emDuvida = computed(() => passo.value === PASSOS.DUVIDA);
const naoAbriu = computed(() => passo.value === PASSOS.ERRO);
const escolhendo = computed(
  () => naoAbriu.value || passo.value === PASSOS.ARQUIVO
);
const fraseDoErro = computed(() => {
  if (naoAbriu.value) return td('ERRO_ABRIR');
  return seguro.erro.value ? t(seguro.erro.value) : '';
});
// Esconder um PDF só não compensa.
const aVista = computed(() =>
  todos.value || arquivos.value.length <= PRIMEIROS + 1
    ? arquivos.value
    : arquivos.value.slice(0, PRIMEIROS)
);
const rotuloDoResto = computed(() =>
  arquivos.value.length < LISTA_CHEIA
    ? td('VER_MAIS', { n: arquivos.value.length - PRIMEIROS })
    : td('VER_MAIS_SEM_NUMERO')
);

watch(
  () => props.aberta,
  aberta => {
    if (!aberta) return;
    todos.value = false;
    seguro.abrir();
  }
);
// A conversa mudou com a gaveta aberta: o que está nela era de outra pessoa.
watch(
  () => props.pessoaId,
  () => props.aberta && seguro.abrir()
);

// A cada etapa nova, o foco vai ao título dela, ou à frase do erro.
const focarNaEtapa = async () => {
  await nextTick();
  const erro = raiz.value?.querySelector('[data-carteira="de-fora-erro"]');
  (erro || raiz.value?.querySelector('[data-titulo-da-etapa]'))?.focus();
};
watch(passo, focarNaEtapa);

// O PDF grande demais nem sai da lista: a etapa é a mesma, e a frase nasce no topo, talvez fora da vista.
const escolher = async origem => {
  await seguro.ler(origem);
  if (escolhendo.value) focarNaEtapa();
};
const verTodos = async () => {
  todos.value = true;
  await nextTick();
  raiz.value
    ?.querySelectorAll('[data-carteira="de-fora-arquivo"]')
    [PRIMEIROS]?.focus();
};
const { arrastando } = useSoltarNaGaveta({
  ativo: () => props.aberta && escolhendo.value,
  aoSoltar: arquivo => escolher({ arquivo }),
});

const terminarCorrecao = () => {
  if (seguro.terminarCorrecao()) focarNaEtapa();
  else conferir.value?.focarOQueFalta();
};
const guardar = async pedido => {
  const guardado = await pedido;
  if (guardado) emit('guardado', guardado);
  else conferir.value?.focarOQueFalta();
};
</script>

<template>
  <GavetaLateral
    :aberta="aberta"
    :titulo="td('TITULO')"
    marca="gaveta-de-fora"
    @fechar="emit('fechar')"
  >
    <div ref="raiz" data-carteira="de-fora" class="flex flex-col gap-6">
      <div v-if="passo === PASSOS.ABRINDO" data-carteira="carregando">
        <EsqueletoDeLista :linhas="3" />
      </div>

      <template v-else-if="escolhendo">
        <section class="flex flex-col items-start gap-2">
          <h3
            data-titulo-da-etapa
            tabindex="-1"
            class="m-0 text-xl font-semibold text-n-slate-12 focus:outline-none"
          >
            {{ td('QUAL_ARQUIVO') }}
          </h3>
          <p
            v-if="fraseDoErro"
            role="alert"
            tabindex="-1"
            data-carteira="de-fora-erro"
            class="m-0 text-base font-medium text-n-ruby-11 focus:outline-none"
          >
            {{ fraseDoErro }}
          </p>
          <p v-else-if="arquivos.length" class="m-0 text-base text-n-slate-11">
            {{ td('APOIO') }}
          </p>
          <Button
            v-if="naoAbriu || seguro.podeTentarDeNovo.value"
            size="lg"
            class="mt-2"
            data-carteira="de-fora-tentar"
            :label="t('RELACIONAMENTOS.COMUM.TENTAR_DE_NOVO')"
            @click="naoAbriu ? seguro.abrir() : seguro.tentarDeNovo()"
          />
        </section>
        <section
          v-if="arquivos.length"
          class="flex flex-col gap-2 sm:mt-2"
          :aria-labelledby="`${id}-da-conversa`"
        >
          <h4
            :id="`${id}-da-conversa`"
            class="m-0 text-base font-medium text-n-slate-12"
          >
            {{ td('DA_CONVERSA') }}
          </h4>
          <ul
            class="p-0 m-0 overflow-hidden list-none border divide-y rounded-xl border-n-weak divide-n-weak"
          >
            <li v-for="arquivo in aVista" :key="arquivo.id">
              <button
                type="button"
                data-carteira="de-fora-arquivo"
                class="flex items-center w-full gap-2 px-4 py-3 rounded-none min-h-11 text-start hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-brand"
                @click="escolher({ anexoId: arquivo.id })"
              >
                <span
                  class="i-lucide-file-text size-5 shrink-0 text-n-blue-11"
                  aria-hidden="true"
                />
                <span class="flex flex-col flex-1 min-w-0">
                  <span
                    class="text-base break-words line-clamp-2 text-n-slate-12"
                    :title="arquivo.nome"
                  >
                    {{ arquivo.nome }}
                  </span>
                  <span class="text-sm text-n-slate-11">
                    {{
                      td(arquivo.doCliente ? 'DO_CLIENTE' : 'DA_CORRETORA', {
                        data: textos.dataInteira(arquivo.quando),
                      })
                    }}
                  </span>
                </span>
                <span
                  class="i-lucide-chevron-right rtl:rotate-180 size-5 shrink-0 text-n-slate-10"
                  aria-hidden="true"
                />
              </button>
            </li>
          </ul>
          <Button
            v-if="aVista.length < arquivos.length"
            link
            size="lg"
            class="self-start min-h-11"
            data-carteira="de-fora-ver-mais"
            :label="rotuloDoResto"
            @click="verTodos"
          />
        </section>
        <SoltarPdf
          v-else-if="!naoAbriu"
          :apoio="td('APOIO')"
          @arquivo="escolher({ arquivo: $event })"
        />
        <div
          v-if="arrastando"
          aria-hidden="true"
          data-carteira="de-fora-arrastando"
          class="absolute inset-0 border-2 border-dashed pointer-events-none border-n-blue-9 bg-n-brand/10"
        />
      </template>

      <div
        v-else-if="passo === PASSOS.LENDO"
        data-carteira="de-fora-lendo"
        role="status"
        class="flex flex-col gap-4"
      >
        <p
          data-titulo-da-etapa
          tabindex="-1"
          class="m-0 text-lg text-n-slate-12 focus:outline-none"
        >
          {{ td(demorando ? 'AINDA_LENDO' : 'LENDO') }}
        </p>
        <div
          aria-hidden="true"
          class="flex flex-col gap-4 p-4 border sm:p-6 rounded-xl border-n-weak"
        >
          <div class="flex gap-2 animate-pulse motion-reduce:animate-none">
            <span class="rounded-md size-5 shrink-0" :class="CINZA" />
            <span class="flex flex-col flex-1 gap-2">
              <span class="w-1/2 h-5 rounded-md" :class="CINZA" />
              <span class="w-1/3 h-5 rounded-md" :class="CINZA" />
            </span>
          </div>
          <div
            v-for="linha in 4"
            :key="linha"
            class="flex justify-between animate-pulse motion-reduce:animate-none"
          >
            <span class="w-1/4 h-5 rounded-md" :class="CINZA" />
            <span class="w-1/3 h-5 rounded-md" :class="CINZA" />
          </div>
        </div>
      </div>

      <section
        v-else-if="emDuvida"
        data-carteira="de-fora-duvida"
        class="flex flex-col gap-2"
      >
        <h3
          data-titulo-da-etapa
          tabindex="-1"
          class="m-0 text-xl font-semibold text-n-slate-12 focus:outline-none"
        >
          {{ td('DUVIDA.TITULO') }}
        </h3>
        <p class="m-0 text-base text-n-slate-11">{{ td('DUVIDA.APOIO') }}</p>
        <VerPdfEscolhido v-bind="seguro.escolhido.value" />
      </section>

      <template v-else>
        <VerPdfEscolhido
          v-if="seguro.dito.value"
          v-bind="seguro.escolhido.value"
          class="-my-2"
        />
        <ConferirDeFora ref="conferir" :seguro="seguro" />
      </template>
    </div>

    <template
      v-if="
        passo === PASSOS.LIDO ||
        emDuvida ||
        naoAbriu ||
        (escolhendo && arquivos.length)
      "
      #rodape
    >
      <EscolherPdf v-if="escolhendo" @arquivo="escolher({ arquivo: $event })" />
      <template v-else-if="emDuvida">
        <Button
          size="lg"
          class="!basis-full sm:!basis-auto"
          data-carteira="e-a-apolice"
          :label="td('DUVIDA.E_A_APOLICE')"
          @click="seguro.dizerQueE()"
        />
        <Button
          v-if="arquivos.length"
          slate
          faded
          size="lg"
          class="!basis-full sm:!basis-auto"
          data-carteira="escolher-outro-pdf"
          :label="td('OUTRO_ARQUIVO')"
          @click="seguro.outroArquivo()"
        />
        <EscolherPdf
          v-else
          class="!basis-full sm:!basis-auto"
          :rotulo="td('OUTRO_ARQUIVO')"
          @arquivo="escolher({ arquivo: $event })"
        />
      </template>
      <Button
        v-else-if="corrigindo"
        size="lg"
        class="w-full"
        data-carteira="de-fora-pronto"
        :label="td('PRONTO')"
        @click="terminarCorrecao"
      />
      <LembreteDeFora
        v-else
        class="!flex-1"
        :nome="nome"
        :erro="seguro.erro.value"
        :guardando="seguro.guardando.value"
        :relendo="seguro.relendo.value"
        :precisa-ler="seguro.precisaLer.value"
        :ultima-resposta="seguro.ultimaResposta.value"
        @responder="guardar(seguro.guardar($event))"
        @ler-de-novo="guardar(seguro.lerEGuardar())"
      />
    </template>
  </GavetaLateral>
</template>
