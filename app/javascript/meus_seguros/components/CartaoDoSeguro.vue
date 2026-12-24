<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { dataPorExtenso, soDigitos } from '../helpers/datas';
import { linkDoWhatsapp } from '../helpers/whatsapp';
import AcaoDoSeguro from './AcaoDoSeguro.vue';

// Um seguro: o que é, até quando vale, o telefone da assistência e a apólice. O que a corretora ainda não tem vira um
// pedido pronto no WhatsApp dela: nenhum botão acaba em "não temos".
const props = defineProps({
  seguro: { type: Object, required: true },
  whatsapp: { type: String, default: '' },
  pdf: { type: String, required: true },
});

const { t, locale } = useI18n();
const tm = (chave, ...resto) => t(`MEUS_SEGUROS.${chave}`, ...resto);

const ICONES = {
  auto: 'i-lucide-car',
  residencial: 'i-lucide-house',
  vida: 'i-lucide-heart-pulse',
  empresarial: 'i-lucide-building-2',
  outro: 'i-lucide-shield-check',
};
const PERTO_DO_FIM = 30;

// Com o socorro principal no botão, os outros se recolhem a partir de dois. Sem saber qual é o principal, todos ficam à
// vista, com o nome da cobertura e o mesmo peso: quem está na estrada não pode ligar para o lugar errado.
const RECOLHE_COM = 2;
const outrosAbertos = ref(false);

const tipo = computed(() =>
  ICONES[props.seguro.tipo] ? props.seguro.tipo : 'outro'
);
const nome = computed(() =>
  tipo.value === 'outro' && props.seguro.ramo
    ? props.seguro.ramo
    : tm(`TIPOS.${tipo.value.toUpperCase()}`)
);
const venceu = computed(() => props.seguro.situacao === 'venceu');
// O telefone é para usar o seguro: o que ainda não começou só mostra a apólice.
const vale = computed(() => props.seguro.situacao === 'vale');
// O selo só aparece quando pede atenção: o resto a data já diz. O que já foi renovado não pede nada.
const vencendo = computed(
  () =>
    vale.value && props.seguro.dias <= PERTO_DO_FIM && !props.seguro.renovado
);
const quando = computed(() => {
  const { situacao, comeca, termina } = props.seguro;
  const data = dia => ({
    data: dataPorExtenso(dia, locale.value.replace('_', '-')),
  });
  if (situacao === 'vai_valer') return tm('QUANDO.VAI_VALER', data(comeca));
  if (situacao === 'venceu') return tm('QUANDO.VENCEU', data(termina));
  return tm('QUANDO.VALE', data(termina));
});
const resumo = computed(() =>
  [nome.value, props.seguro.seguradora].filter(Boolean).join(', ')
);
const pedir = chave =>
  linkDoWhatsapp(props.whatsapp, tm(chave, { seguro: resumo.value }));
const renovar = computed(
  () => (venceu.value || vencendo.value) && pedir('RENOVAR.TEXTO')
);
const telefones = computed(() => props.seguro.assistencia || []);
const principal = computed(() => telefones.value.find(item => item.principal));
const outros = computed(() => telefones.value.filter(item => !item.principal));
const recolhe = computed(
  () => principal.value && outros.value.length >= RECOLHE_COM
);
const escolher = computed(() => !principal.value && telefones.value.length > 1);
// O botão forte diz para que serve naquele seguro. Nos outros tipos, vale o nome que está na apólice.
const COM_SOCORRO = ['auto', 'residencial'];
const socorro = computed(() =>
  COM_SOCORRO.includes(tipo.value)
    ? tm(`SOCORRO.${tipo.value.toUpperCase()}`)
    : principal.value?.nome
);
// Com DDD vai o +55, que completa de qualquer cidade. O 0800 e o 4004 vão como estão.
const ligar = telefone => {
  const numero = soDigitos(telefone);
  if (numero.startsWith('0') || numero.length < 10) return `tel:${numero}`;
  return numero.length < 12 ? `tel:+55${numero}` : `tel:+${numero}`;
};
</script>

<template>
  <li
    data-seguro
    class="flex flex-col gap-4 rounded-2xl border border-solid border-bk-line bg-bk-card p-4 shadow-sm md:p-6"
  >
    <div class="flex items-start gap-3">
      <span
        aria-hidden="true"
        class="flex size-11 shrink-0 items-center justify-center rounded-xl bg-bk-inset text-[var(--brand)]"
      >
        <span class="size-6" :class="ICONES[tipo]" />
      </span>
      <div class="flex min-w-0 flex-1 flex-col items-start gap-1">
        <h2 class="m-0 text-lg font-semibold leading-snug text-bk-strong">
          {{ nome }}
        </h2>
        <p class="m-0 text-base text-bk-medium [overflow-wrap:anywhere]">
          {{ [seguro.seguradora, seguro.bem].filter(Boolean).join(' · ') }}
        </p>
        <p
          class="m-0 text-base font-medium"
          :class="venceu ? 'text-bk-danger-text' : 'text-bk-strong'"
        >
          {{ quando }}
        </p>
        <span
          v-if="vencendo"
          data-selo
          class="rounded-full bg-bk-warn px-3 py-1 text-sm font-semibold text-bk-warn-ink"
        >
          {{ tm('VENCE_EM', { count: seguro.dias }, seguro.dias) }}
        </span>
      </div>
    </div>

    <div class="flex flex-col gap-3">
      <template v-if="!venceu">
        <template v-if="vale">
          <AcaoDoSeguro
            v-if="principal"
            data-assistencia
            forte
            icone="i-lucide-phone"
            :titulo="socorro"
            :detalhe="principal.telefone"
            :href="ligar(principal.telefone)"
          />
          <AcaoDoSeguro
            v-else-if="!telefones.length && whatsapp"
            data-assistencia
            fora
            icone="i-ri-whatsapp-line"
            :titulo="tm('ASSISTENCIA.PEDIR')"
            :href="pedir('ASSISTENCIA.PEDIR_TEXTO')"
          />
          <p
            v-if="escolher"
            data-escolher
            class="m-0 -mb-1 text-base font-medium text-bk-strong"
          >
            {{ tm('ASSISTENCIA.ESCOLHER') }}
          </p>
          <button
            v-if="recolhe"
            type="button"
            data-outros-telefones
            class="flex min-h-12 w-full items-center gap-2 rounded-xl bg-transparent px-4 text-start text-base font-semibold text-[var(--brand)] hover:bg-bk-hover focus-visible:outline focus-visible:outline-2 focus-visible:outline-[var(--brand)]"
            :aria-expanded="outrosAbertos"
            @click="outrosAbertos = !outrosAbertos"
          >
            <span class="flex w-8 shrink-0 justify-center" aria-hidden="true">
              <span
                class="i-lucide-chevron-down size-6 transition"
                :class="{ 'rotate-180': outrosAbertos }"
              />
            </span>
            {{ tm('ASSISTENCIA.OUTROS') }}
          </button>
          <template v-if="outrosAbertos || !recolhe">
            <AcaoDoSeguro
              v-for="item in outros"
              :key="item.telefone"
              data-telefone
              icone="i-lucide-phone"
              :titulo="item.nome"
              :detalhe="item.telefone"
              :href="ligar(item.telefone)"
            />
          </template>
        </template>
        <AcaoDoSeguro
          v-if="seguro.temPdf"
          data-pdf
          icone="i-lucide-file-text"
          :titulo="tm('PDF.VER')"
          :href="pdf"
          fora
        />
        <AcaoDoSeguro
          v-else-if="whatsapp"
          data-pdf
          fora
          icone="i-ri-whatsapp-line"
          :titulo="tm('PDF.PEDIR')"
          :href="pedir('PDF.PEDIR_TEXTO')"
        />
      </template>
      <AcaoDoSeguro
        v-if="renovar"
        data-renovar
        fora
        :forte="venceu"
        icone="i-lucide-refresh-cw"
        :titulo="tm('RENOVAR.ACAO')"
        :href="renovar"
      />
    </div>
  </li>
</template>
