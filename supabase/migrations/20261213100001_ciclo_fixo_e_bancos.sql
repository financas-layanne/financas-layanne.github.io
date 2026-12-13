-- Ajustes da auditoria da regra do salario no dia 4 (ESPECIFICACAO.md 15.1) e
-- padroes dos bancos desta dona (15.2).
--
-- 1. FRONTEIRA DO CICLO FIXA NO DIA 4. Com a fronteira acompanhando o salario
--    antecipado (sexta 02 ou 03 quando o dia 4 cai no fim de semana), o ciclo
--    que comeca no dia 2 contem os dias 2 e 3 duas vezes e o que comeca no 4
--    nao contem nenhum -- justamente os dias de vencimento de contas. Isso
--    quebrava o casamento de recorrentes, dia_no_ciclo (datas inventadas) e o
--    mapeamento fatura -> ciclo para vencimentos de 1 a 3. Agora o ciclo M vai
--    sempre de 04/M a 03/M+1. data_recebimento() continua sendo o dia REAL do
--    deposito (sexta antecipada): o salario casa pelo ciclo de data + 5 (passo
--    2b) e a folha tem data de caixa nesse dia (v_fluxo).
-- 2. SALDO DE HOJE entre o deposito antecipado e o dia 4: o pendente desconta o
--    que pertence a ciclos seguintes mas ja passou pela conta (o salario de
--    outubro lido no sabado 03/10 nao conta duas vezes).
-- 3. CASAMENTO DE RECORRENTES escolhe o ciclo por recorrente (vizinho com data
--    prevista a ate 5 dias e execucao livre); opcoes_de_vinculo oferece os
--    vizinhos.
-- 4. CONFIG da usuaria existente (sem ela, credito fica sem ciclo).
-- 5. Bancos: aplicacao/resgate em CDB/RDB na conta corrente = Guardar/Resgate
--    da poupanca; pagamento de fatura do cartao Itau (tipo OUTROS).

create or replace function ciclo(d date)
returns date language sql immutable as $$
  select case when extract(day from d) >= dia_salario()
              then  date_trunc('month', d)::date
              else (date_trunc('month', d) - interval '1 month')::date
         end;
$$;

create or replace function ciclo_inicio(c date)
returns date language sql immutable as $$
  select date_trunc('month', c)::date + (dia_salario() - 1);
$$;

create or replace function ciclo_fim(c date)
returns date language sql immutable as $$
  select (date_trunc('month', c) + interval '1 month')::date + (dia_salario() - 2);
$$;

-- 1. v_fluxo: unica mudanca, a data de caixa da folha = dia real do deposito.
create or replace view v_fluxo with (security_invoker = true) as
 SELECT origem_id,
    origem,
    user_id,
    descricao,
    tipo,
    categoria_id,
    meio_pagamento,
    ciclo,
    valor,
    status,
    data_efetiva,
    categoria_nome,
    data_compra,
    dia_referencia,
        CASE
            WHEN (meio_pagamento = 'credito'::meio_pagamento) THEN fatura_vencimento_no_ciclo(ciclo, user_id)
            ELSE NULL::date
        END AS fatura_vencimento,
        CASE
            WHEN (meio_pagamento = 'credito'::meio_pagamento) THEN fatura_vencimento_no_ciclo(ciclo, user_id)
            WHEN (data_efetiva IS NOT NULL) THEN data_efetiva
            WHEN (meio_pagamento = 'folha'::meio_pagamento) THEN data_recebimento(ciclo)
            WHEN (origem = 'parcelamento'::text) THEN dia_no_ciclo(ciclo, (EXTRACT(day FROM data_compra))::integer)
            WHEN (dia_referencia IS NOT NULL) THEN dia_no_ciclo(ciclo, (dia_referencia)::integer)
            ELSE NULL::date
        END AS data_caixa,
    provisorio
   FROM ( SELECT v_parcelas.origem_id,
            v_parcelas.origem,
            v_parcelas.user_id,
            (((((v_parcelas.descricao || ' ('::text) || v_parcelas.numero_parcela) || '/'::text) || v_parcelas.num_parcelas) || ')'::text) AS descricao,
            'despesa'::tipo_lancamento AS tipo,
            v_parcelas.categoria_id,
            v_parcelas.meio_pagamento,
            v_parcelas.ciclo,
            v_parcelas.valor,
            'pago'::status_execucao AS status,
            NULL::date AS data_efetiva,
            v_parcelas.categoria_nome,
            v_parcelas.data_compra,
            NULL::smallint AS dia_referencia,
            false AS provisorio
           FROM v_parcelas
        UNION ALL
         SELECT v_recorrentes_ciclo.origem_id,
            v_recorrentes_ciclo.origem,
            v_recorrentes_ciclo.user_id,
            v_recorrentes_ciclo.descricao,
            v_recorrentes_ciclo.tipo,
            v_recorrentes_ciclo.categoria_id,
            v_recorrentes_ciclo.meio_pagamento,
            v_recorrentes_ciclo.ciclo,
            v_recorrentes_ciclo.valor,
            v_recorrentes_ciclo.status,
            v_recorrentes_ciclo.data_efetiva,
            v_recorrentes_ciclo.categoria_nome,
            NULL::date AS data_compra,
            v_recorrentes_ciclo.dia_referencia,
            false
           FROM v_recorrentes_ciclo
        UNION ALL
         SELECT v_avulsos.origem_id,
            v_avulsos.origem,
            v_avulsos.user_id,
            v_avulsos.descricao,
            v_avulsos.tipo,
            v_avulsos.categoria_id,
            v_avulsos.meio_pagamento,
            v_avulsos.ciclo,
            v_avulsos.valor,
            v_avulsos.status,
            v_avulsos.data_efetiva,
            v_avulsos.categoria_nome,
            NULL::date AS data_compra,
            NULL::smallint AS dia_referencia,
            false
           FROM v_avulsos
        UNION ALL
         SELECT v_descontos_ciclo.origem_id,
            v_descontos_ciclo.origem,
            v_descontos_ciclo.user_id,
            v_descontos_ciclo.descricao,
            v_descontos_ciclo.tipo,
            v_descontos_ciclo.categoria_id,
            v_descontos_ciclo.meio_pagamento,
            v_descontos_ciclo.ciclo,
            v_descontos_ciclo.valor,
            v_descontos_ciclo.status,
            v_descontos_ciclo.data_efetiva,
            v_descontos_ciclo.categoria_nome,
            v_descontos_ciclo.data_compra,
            v_descontos_ciclo.dia_referencia,
            false
           FROM v_descontos_ciclo
        UNION ALL
         SELECT v_banco_provisorio.origem_id,
            v_banco_provisorio.origem,
            v_banco_provisorio.user_id,
            v_banco_provisorio.descricao,
            v_banco_provisorio.tipo,
            v_banco_provisorio.categoria_id,
            v_banco_provisorio.meio_pagamento,
            v_banco_provisorio.ciclo,
            v_banco_provisorio.valor,
            v_banco_provisorio.status,
            v_banco_provisorio.data_efetiva,
            v_banco_provisorio.categoria_nome,
            v_banco_provisorio.data_compra,
            v_banco_provisorio.dia_referencia,
            true
           FROM v_banco_provisorio) f;

-- 2. Pendente do saldo de hoje atravessando ciclos.
create or replace view v_ancora_saldo with (security_invoker = true) as
with ancora as (
  select distinct on (s.user_id) s.user_id, s.ciclo, s.valor_apurado, s.data_apuracao
  from saldos s
  order by s.user_id, s.ciclo desc
)
select a.user_id,
       a.ciclo,
       a.data_apuracao,
       a.valor_apurado,
       coalesce(p.pendente, 0::numeric) as pendente,
       a.valor_apurado + coalesce(p.pendente, 0::numeric) as saldo_fim_ciclo
from ancora a
left join lateral (
  select sum(case when f.tipo = 'receita' then f.valor else -f.valor end
             * case when f.ciclo = a.ciclo then 1 else -1 end) as pendente
  from v_fluxo f
  where f.user_id = a.user_id
    and a.data_apuracao is not null
    and f.status is distinct from 'cancelado'
    and (   (f.ciclo = a.ciclo and f.data_caixa > a.data_apuracao)   -- do ciclo, ainda vai acontecer
         or (f.ciclo > a.ciclo and f.data_caixa <= a.data_apuracao))  -- de ciclo seguinte, ja aconteceu
) p on true;

-- 3. Ciclo de um recorrente para uma transacao do banco.
create or replace function ciclo_do_recorrente(u uuid, r recorrentes, t transacoes_bancarias, ciclo_t date, desc_t text)
returns date language sql stable
set search_path = public, extensions as $$
  select v.c
  from (values (ciclo_t, 0),
               ((ciclo_t - interval '1 month')::date, 1),
               ((ciclo_t + interval '1 month')::date, 1)) as v(c, vizinho)
  left join execucoes e on e.user_id = u and e.recorrente_id = r.id and e.ciclo = v.c
  where (v.vizinho = 0
         or (r.meio_pagamento <> 'credito' and abs(t.data - dia_no_ciclo(v.c, r.dia_referencia)) <= 5))
    and ciclo_caixa(r.data_inicio, r.meio_pagamento, u) <= v.c
    and (r.data_fim is null or v.c <= ciclo_caixa(r.data_fim, r.meio_pagamento, u))
    and (t.valor = coalesce(e.valor_realizado, r.valor_previsto)
         or (r.nome_banco = desc_t and t.valor between coalesce(e.valor_realizado, r.valor_previsto) * 0.8
                                              and coalesce(e.valor_realizado, r.valor_previsto) * 1.2))
    and not exists (select 1 from transacoes_bancarias o
                    where o.user_id = u and o.vinculo_tipo = 'execucao' and o.vinculo_id = e.id)
  order by abs(t.data - dia_no_ciclo(v.c, r.dia_referencia)), v.vizinho
  limit 1;
$$;
revoke all on function ciclo_do_recorrente(uuid, recorrentes, transacoes_bancarias, date, text) from public, anon, authenticated;

-- 5. Investimento na conta corrente (texto dos extratos do Inter e do Nubank).
create or replace function eh_movimento_investimento(t transacoes_bancarias)
returns boolean language sql stable
set search_path = public, extensions as $$
  select coalesce(t.tipo_conta = 'BANK'
    and t.tipo_operacao in ('OUTROS', 'RESGATE_APLIC_FINANCEIRA', 'APLICACAO_FINANCEIRA')
    and normalizar_descricao(t.descricao) ~ '^((aplicacao|resgate)( de)? (cdb|rdb|lci|lca|poupanca|tesouro)|estorno aplicacao)', false);
$$;
revoke all on function eh_movimento_investimento(transacoes_bancarias) from public, anon;
grant execute on function eh_movimento_investimento(transacoes_bancarias) to authenticated;

create or replace function eh_pagamento_de_fatura(t transacoes_bancarias)
returns boolean language sql stable
set search_path = public, extensions as $$
  select coalesce(t.tipo_conta = 'CREDIT' and t.sentido = 'receita'
    and (t.tipo_operacao = 'PAGAMENTO_FATURA'
         or (t.tipo_operacao in ('PAGAMENTO', 'OUTROS')   -- Itau: OUTROS
             and normalizar_descricao(t.descricao) ~ '^pagamento (de fatura|on ?line|recebido|efetuado|pix|com saldo)')), false);
$$;

create or replace function public.casar_transacoes_bancarias(uid uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  u uuid := usuario_efetivo(uid);
  t transacoes_bancarias;
  par uuid;
  ciclo_sal date;
  cand jsonb;
  n int;
  auto_ok boolean;
  ref_compra date;
  ciclo_t date;
  meio_t meio_pagamento;
  desc_t text;
  p_alvo record;
  r_alvo record;
  a_alvo record;
  casadas int := 0;
  alvos uuid[];
  compra_t date;
  cat_enc uuid;
  poupancas text[];
  q_alvo record;
  tem_par boolean;
  movimento boolean;
  tipo_mov tipo_lancamento;
  rec_id uuid;
begin
  perform public.exigir_mfa();  -- 14.32
  select coalesce(array_agg(c.conta_pluggy_id), '{}') into poupancas
    from contas_pluggy c where c.user_id = u and c.eh_poupanca;
  for t in
    select * from transacoes_bancarias
    where user_id = u and estado = 'para_revisar'
    order by data, id
  loop
    if (select estado from transacoes_bancarias where id = t.id) <> 'para_revisar' then
      continue;
    end if;
    cand := '[]'::jsonb;
    auto_ok := not t.bloquear_auto;
    meio_t := coalesce(t.meio_inferido, case when t.tipo_conta = 'CREDIT' then 'credito' else 'debito' end::meio_pagamento);
    ciclo_t := ciclo_caixa(t.data, meio_t, u);
    ref_compra := coalesce(t.data_compra_original, t.data);
    desc_t := normalizar_descricao(t.descricao);

    -- P. Conta poupanca (14.43). Conta o movimento DA POUPANCA, com o sinal
    -- da conta corrente: entrou na poupanca = Guardar (despesa); saiu =
    -- Resgate (receita). O outro lado, numa conta conectada, vira 'interna'.
    -- Se esse outro lado ja conta (lancado por voce ou pelo motor), a
    -- poupanca e que vira 'interna'. Rendimento e o que nao e transferencia
    -- ficam so na poupanca (ignorada).
    if t.conta_pluggy_id = any(poupancas) then
      if not auto_ok then
        continue;  -- desfeita por voce: espera "Contar na poupanca" ou "Ignorar"
      end if;
      -- Rendimento, tarifa e IOF: so na poupanca, sem procurar par (um gasto
      -- de mesmo valor no mesmo banco nao e o outro lado).
      if eh_rendimento_poupanca(t) then
        update transacoes_bancarias
           set estado = 'ignorada', candidatos = '[]'::jsonb,
               vinculo_automatico = true, atualizada_em = now()
         where id = t.id and user_id = u;
        casadas := casadas + 1;
        continue;
      end if;
      select q.id, q.estado into q_alvo
      from transacoes_bancarias q
      join contas_pluggy cq on cq.user_id = q.user_id and cq.conta_pluggy_id = q.conta_pluggy_id
      where q.user_id = u and q.id <> t.id and q.tipo_conta = 'BANK' and not cq.eh_poupanca
        and q.removida_em is null
        and (q.estado in ('confirmada', 'vinculada') or not q.bloquear_auto)
        and q.sentido <> t.sentido and q.valor = t.valor and abs(q.data - t.data) <= 1
        and q.transferencia_propria is not false
        and (eh_transferencia(q)
             or cq.item_id = (select c2.item_id from contas_pluggy c2
                               where c2.user_id = u and c2.conta_pluggy_id = t.conta_pluggy_id))
        and (   (q.estado in ('para_revisar', 'ignorada') and q.vinculo_tipo is null)
             or (q.estado in ('confirmada', 'vinculada') and q.vinculo_tipo in ('avulso', 'execucao')))
        and not exists (select 1 from transacoes_bancarias x
                        where x.user_id = u and x.vinculo_tipo = 'interna' and x.vinculo_id = q.id)
      order by (q.estado in ('confirmada', 'vinculada')) desc, abs(q.data - t.data), q.data, q.id
      limit 1;
      tem_par := found;
      if tem_par then
        if q_alvo.estado in ('confirmada', 'vinculada') then
          perform _vincular(t.id, u, 'interna', q_alvo.id, true, null);
          casadas := casadas + 1;
          continue;
        end if;
      end if;
      movimento := tem_par
        or t.transferencia_propria = true
        or (eh_transferencia(t) and t.transferencia_propria is null);
      if not movimento then
        update transacoes_bancarias
           set estado = 'ignorada', candidatos = '[]'::jsonb,
               vinculo_automatico = true, atualizada_em = now()
         where id = t.id and user_id = u;
        casadas := casadas + 1;
        continue;
      end if;
      tipo_mov := case when t.sentido = 'receita' then 'despesa' else 'receita' end::tipo_lancamento;
      -- Valor fixo (nao estimado) de Guardar/Resgate, mesmo valor, no ciclo.
      select r.id into rec_id
      from recorrentes r
      join categorias cr on cr.id = r.categoria_id
      left join execucoes e on e.user_id = u and e.recorrente_id = r.id and e.ciclo = ciclo_t
      where r.user_id = u and r.ativo and not r.estimado and r.tipo = tipo_mov
        and cr.papel = papel_poupanca(tipo_mov)
        and r.meio_pagamento not in ('credito', 'folha')
        and ciclo_caixa(r.data_inicio, r.meio_pagamento, u) <= ciclo_t
        and (r.data_fim is null or ciclo_t <= ciclo_caixa(r.data_fim, r.meio_pagamento, u))
        and t.valor = coalesce(e.valor_realizado, r.valor_previsto)
        and not exists (select 1 from transacoes_bancarias o
                        where o.user_id = u and o.vinculo_tipo = 'execucao' and o.vinculo_id = e.id)
      order by abs(t.data - dia_no_ciclo(ciclo_t, r.dia_referencia)) nulls last, r.id
      limit 1;
      if rec_id is not null then
        perform _pagar_execucao(t.id, u, rec_id, ciclo_t, t.valor, t.data, true);
      else
        insert into avulsos (user_id, data, descricao, tipo, categoria_id, meio_pagamento, valor, transacao_banco_id)
        values (u, t.data, t.descricao, tipo_mov, _categoria_poupanca(u, tipo_mov), meio_t, t.valor, t.id)
        returning id into par;
        update transacoes_bancarias
           set estado = 'confirmada', vinculo_tipo = 'avulso', vinculo_id = par,
               vinculo_automatico = true, candidatos = '[]'::jsonb, atualizada_em = now()
         where id = t.id and user_id = u;
      end if;
      casadas := casadas + 1;
      if tem_par then
        perform _vincular(q_alvo.id, u, 'interna', t.id, true, null);
        casadas := casadas + 1;
      end if;
      continue;
    end if;

    -- P2. Lado da conta corrente de um movimento da poupanca que ja conta.
    if t.tipo_conta = 'BANK' and auto_ok and t.transferencia_propria is not false
       and cardinality(poupancas) > 0 then
      select s.id into par
      from transacoes_bancarias s
      where s.user_id = u and s.conta_pluggy_id = any(poupancas) and s.removida_em is null
        and s.estado in ('confirmada', 'vinculada') and s.vinculo_tipo in ('avulso', 'execucao')
        and s.sentido <> t.sentido and s.valor = t.valor and abs(s.data - t.data) <= 1
        and (eh_transferencia(t)
             or (select c1.item_id from contas_pluggy c1
                  where c1.user_id = u and c1.conta_pluggy_id = t.conta_pluggy_id)
              = (select c2.item_id from contas_pluggy c2
                  where c2.user_id = u and c2.conta_pluggy_id = s.conta_pluggy_id))
        and not exists (select 1 from transacoes_bancarias x
                        where x.user_id = u and x.vinculo_tipo = 'interna' and x.vinculo_id = s.id)
      order by abs(s.data - t.data), s.id
      limit 1;
      if par is not null then
        perform _vincular(t.id, u, 'interna', par, true, null);
        casadas := casadas + 1;
        continue;
      end if;
    end if;

    -- 0. Transferencia interna: o outro lado esta numa conta conectada.
    --    (14.33: basta um lado do proprio CPF se o nome aparece nos dois.)
    if eh_transferencia(t) and auto_ok then
      select q.id into par
      from transacoes_bancarias q
      where q.user_id = u and q.estado = 'para_revisar' and not q.bloquear_auto
        and q.id <> t.id and q.conta_pluggy_id <> t.conta_pluggy_id
        and eh_transferencia(q)
        and not (q.conta_pluggy_id = any(poupancas))  -- 14.43: o passo P cuida
        and (   (t.transferencia_propria = true and q.transferencia_propria = true)
             or ((t.transferencia_propria = true or q.transferencia_propria = true)
                 and palavras_em_comum(t.descricao, q.descricao) >= 2))
        and q.sentido <> t.sentido and q.valor = t.valor and abs(q.data - t.data) <= 1
      order by (t.transferencia_propria is true and q.transferencia_propria is true) desc,
               abs(q.data - t.data), q.data, q.id
      limit 1;
      if par is not null then
        perform _vincular(t.id, u, 'interna', par, true, null);
        perform _vincular(par, u, 'interna', t.id, true, null);
        casadas := casadas + 2;
        continue;
      end if;
    end if;

    -- 0x. Transferencia do proprio CPF que ficou sem par por mais de 3 dias:
    -- foi para (ou veio de) conta sua nao conectada. Nao conta (14.37).
    if eh_transferencia(t) and t.transferencia_propria = true and auto_ok
       and t.data <= current_date - 3 then
      update transacoes_bancarias
         set estado = 'ignorada', candidatos = '[]'::jsonb,
             vinculo_automatico = true, atualizada_em = now()
       where id = t.id and user_id = u;
      casadas := casadas + 1;
      continue;
    end if;

    -- 0b. Lancamentos que se anulam no proprio cartao (Nubank), de mesmo valor,
    -- sentidos opostos, mesmo dia (+-1): "Credito de atraso" x "Saldo em
    -- atraso" (saldo atrasado indo para a fatura seguinte) e "Encerramento de
    -- divida" x "Juros de divida encerrada" (juros cobrados e estornados).
    -- (14.28: vale em qualquer tipo de conta; o par exige a mesma conta.)
    if grupo_par_neutro(desc_t) is not null and auto_ok then
      select q.id into par
      from transacoes_bancarias q
      where q.user_id = u and q.estado = 'para_revisar' and not q.bloquear_auto
        and q.id <> t.id and q.conta_pluggy_id = t.conta_pluggy_id
        and grupo_par_neutro(normalizar_descricao(q.descricao)) = grupo_par_neutro(desc_t)
        and q.sentido <> t.sentido and q.valor = t.valor and abs(q.data - t.data) <= 1
      order by abs(q.data - t.data), q.id
      limit 1;
      if par is not null then
        perform _vincular(t.id, u, 'interna', par, true, null);
        perform _vincular(par, u, 'interna', t.id, true, null);
        casadas := casadas + 2;
        continue;
      end if;
    end if;

    -- 0d. Pix enviado com cartao (14.28): o gasto e a cobranca do cartao.
    if eh_pix_com_cartao(t) and auto_ok then
      perform _vincular(t.id, u, 'liquidacao', null, true, null);
      casadas := casadas + 1;
      continue;
    end if;

    -- 0e. Pix no credito ja lancado pelo usuario (14.30): a cobranca do
    -- cartao e o gasto; um avulso de mesmo valor do Pix (+-2 dias), livre ou
    -- preso a um movimento de carteira (recarga/retirada/pix com cartao),
    -- passa para ela com o valor do cartao e meio credito.
    if t.tipo_conta = 'CREDIT' and t.sentido = 'despesa' and auto_ok
       and recarga_do_pix_no_credito(t) is not null then
      select array_agg(a.id) into alvos
      from avulsos a
      left join transacoes_bancarias w on w.id = a.transacao_banco_id
      where a.user_id = u and a.tipo = 'despesa'
        and a.valor in (recarga_do_pix_no_credito(t), t.valor)
        and abs(a.data - t.data) <= 2
        and (a.transacao_banco_id is null
             or grupo_par_neutro(normalizar_descricao(w.descricao)) = 3
             or eh_pix_com_cartao(w));
      if coalesce(array_length(alvos, 1), 0) = 1 then
        select a.* into a_alvo from avulsos a where a.id = alvos[1];
        if a_alvo.transacao_banco_id is not null then
          -- o movimento de carteira volta ao motor (vira par neutro/liquidacao)
          update avulsos set transacao_banco_id = null where id = a_alvo.id and user_id = u;
          update transacoes_bancarias
             set estado = 'para_revisar', vinculo_tipo = null, vinculo_id = null,
                 vinculo_automatico = false, vinculo_anterior = null, atualizada_em = now()
           where id = a_alvo.transacao_banco_id and user_id = u;
        end if;
        update avulsos set valor = t.valor, meio_pagamento = 'credito'
         where id = a_alvo.id and user_id = u;
        perform _vincular(t.id, u, 'avulso', a_alvo.id, true,
          jsonb_build_object('valor', a_alvo.valor, 'meio_pagamento', a_alvo.meio_pagamento, 'data', a_alvo.data));
        casadas := casadas + 1;
        continue;
      end if;
    end if;

    -- 0c. Credito do saldo financiado de fatura parcelada: receita (14.25).
    if eh_credito_fatura_parcelada(t) and auto_ok then
      cat_enc := _categoria_credito_fatura(u);
      insert into avulsos (user_id, data, descricao, tipo, categoria_id, meio_pagamento, valor, transacao_banco_id)
      values (u, t.data, t.descricao, 'receita', cat_enc, meio_t, t.valor, t.id)
      returning id into par;
      update transacoes_bancarias
         set estado = 'confirmada', vinculo_tipo = 'avulso', vinculo_id = par,
             vinculo_automatico = true, candidatos = '[]'::jsonb, atualizada_em = now()
       where id = t.id and user_id = u;
      casadas := casadas + 1;
      continue;
    end if;

    -- 1. Liquidacao de fatura (14.33: tambem "PAGAMENTO" com descricao de
    --    pagamento, e qualquer saida da conta com o mesmo valor em +-3 dias).
    if eh_pagamento_de_fatura(t) then
      if auto_ok then
        perform _vincular(t.id, u, 'liquidacao', null, true, null);
        casadas := casadas + 1;
        continue;
      end if;
      cand := cand || jsonb_build_array(jsonb_build_object('tipo', 'liquidacao'));
    elsif t.tipo_conta = 'BANK' and t.sentido = 'despesa' and exists (
      select 1 from transacoes_bancarias c
      where c.user_id = u and eh_pagamento_de_fatura(c) and c.removida_em is null
        and c.valor = t.valor and abs(c.data - t.data) <= 3
    ) then
      if auto_ok then
        perform _vincular(t.id, u, 'liquidacao', null, true, null);
        casadas := casadas + 1;
        continue;
      end if;
      cand := cand || jsonb_build_array(jsonb_build_object('tipo', 'liquidacao'));
    end if;

    -- 2. Parcelada: so parcelamento cadastrado.
    if eh_parcelada(t) then
      compra_t := compra_da_parcela(t);

      -- 2a. Serie ja vinculada (por voce ou pelo motor): mesma conta, mesma
      -- descricao sem o "n/m", mesmo total, mesma compra. Com data original
      -- dos dois lados, +-5 dias; so com a data da cobranca (que anda alguns
      -- dias por fatura), +-40.
      select array_agg(distinct o.vinculo_id) into alvos
      from transacoes_bancarias o
      where o.user_id = u and o.estado = 'vinculada' and o.vinculo_tipo = 'parcelamento'
        and o.id <> t.id and o.conta_pluggy_id = t.conta_pluggy_id
        and o.parcela_total = t.parcela_total
        and normalizar_descricao(o.descricao) = desc_t
        and abs(o.valor - t.valor) <= greatest(t.valor * 0.03, 0.10)
        and abs(compra_da_parcela(o) - compra_t)
              <= case when compra_original_confiavel(o) and compra_original_confiavel(t)
                      then 5 else 40 end
        -- a mesma parcela desta serie ainda nao vinculada (outra serie do
        -- mesmo pedido dividido, de outro valor, nao conta -- 14.30)
        and not exists (
          select 1 from transacoes_bancarias x
          where x.user_id = u and x.vinculo_tipo = 'parcelamento' and x.vinculo_id = o.vinculo_id
            and x.parcela_numero is not distinct from t.parcela_numero and x.id <> t.id
            and abs(x.valor - t.valor) <= greatest(t.valor * 0.03, 0.10));
      if coalesce(array_length(alvos, 1), 0) = 1 and auto_ok then
        perform _vincular(t.id, u, 'parcelamento', alvos[1], true, null);
        casadas := casadas + 1;
        continue;
      end if;

      -- 2b. Parcelamento cadastrado: total e compra batem, valor ate 2%.
      select count(*) into n
      from parcelamentos p
      where p.user_id = u and p.meio_pagamento = 'credito'
        and abs(p.valor_parcela - t.valor) <= greatest(t.valor * 0.02, 0.05)
        and p.num_parcelas = t.parcela_total
        and abs(p.data_compra - compra_t) <= 5
        and not exists (
          select 1 from transacoes_bancarias o
          where o.user_id = u and o.vinculo_tipo = 'parcelamento' and o.vinculo_id = p.id
            and o.parcela_numero is not distinct from t.parcela_numero and o.id <> t.id);
      if n = 1 and auto_ok then
        select p.* into p_alvo
        from parcelamentos p
        where p.user_id = u and p.meio_pagamento = 'credito'
          and abs(p.valor_parcela - t.valor) <= greatest(t.valor * 0.02, 0.05)
          and p.num_parcelas = t.parcela_total
          and abs(p.data_compra - compra_t) <= 5
          and not exists (
            select 1 from transacoes_bancarias o
            where o.user_id = u and o.vinculo_tipo = 'parcelamento' and o.vinculo_id = p.id
              and o.parcela_numero is not distinct from t.parcela_numero and o.id <> t.id);
        perform _vincular(t.id, u, 'parcelamento', p_alvo.id, true, null);
        casadas := casadas + 1;
        continue;
      end if;

      -- 2e. Pedido dividido em series (14.30): o grupo desta parcela (mesma
      -- conta, descricao, numero, total e compra +-5 dias, 2+ linhas de
      -- valores diferentes) soma a parcela de UM parcelamento (ate 2%).
      select array_agg(p.id) into alvos
      from parcelamentos p
      cross join lateral (
        select count(*) as qtd, sum(g.valor) as soma, array_agg(g.id) as ids
        from transacoes_bancarias g
        where g.user_id = u and g.removida_em is null and g.conta_pluggy_id = t.conta_pluggy_id
          and normalizar_descricao(g.descricao) = desc_t
          and g.parcela_total = t.parcela_total
          and g.parcela_numero is not distinct from t.parcela_numero
          and abs(compra_da_parcela(g) - compra_t) <= 5
          and (g.estado = 'para_revisar' or (g.vinculo_tipo = 'parcelamento' and g.vinculo_id = p.id))
      ) grp
      where p.user_id = u and p.meio_pagamento = 'credito'
        and p.num_parcelas = t.parcela_total
        and abs(p.data_compra - compra_t) <= 5
        and grp.qtd >= 2
        and abs(p.valor_parcela - grp.soma) <= greatest(p.valor_parcela * 0.02, 0.10)
        and not exists (
          select 1 from transacoes_bancarias o
          where o.user_id = u and o.vinculo_tipo = 'parcelamento' and o.vinculo_id = p.id
            and o.parcela_numero is not distinct from t.parcela_numero
            and not (o.id = any(grp.ids)));
      if coalesce(array_length(alvos, 1), 0) = 1 and auto_ok then
        perform _vincular(t.id, u, 'parcelamento', alvos[1], true, null);
        casadas := casadas + 1;
        continue;
      end if;
      cand := cand || (
        select coalesce(jsonb_agg(jsonb_build_object('tipo', 'parcelamento', 'id', p.id,
                 'descricao', p.descricao, 'valor', p.valor_parcela)), '[]'::jsonb)
        from parcelamentos p where p.id = any(coalesce(alvos, '{}')));
      cand := cand || (
        select coalesce(jsonb_agg(jsonb_build_object('tipo', 'parcelamento', 'id', p.id,
                 'descricao', p.descricao, 'valor', p.valor_parcela)), '[]'::jsonb)
        from parcelamentos p
        where p.user_id = u and p.meio_pagamento = 'credito'
          and not (p.id = any(coalesce(alvos, '{}')))
          and abs(p.valor_parcela - t.valor) <= t.valor * 0.05
          and p.num_parcelas = coalesce(t.parcela_total, p.num_parcelas));
      update transacoes_bancarias set candidatos = cand, atualizada_em = now()
       where id = t.id and user_id = u;
      continue;
    end if;

    -- 2c. "Parcelamento de Fatura" sem "n/m" (Nubank): valor ate 2% de um
    -- parcelamento no cartao, cobranca dentro do periodo dele, uma por mes.
    if t.tipo_conta = 'CREDIT' and t.sentido = 'despesa' and t.parcela_total is null
       and desc_t like 'parcelamento de fatura%' then
      select array_agg(p.id) into alvos
      from parcelamentos p
      where p.user_id = u and p.meio_pagamento = 'credito'
        and abs(p.valor_parcela - t.valor) <= greatest(t.valor * 0.02, 0.05)
        and t.data between p.data_compra - 10
                       and (p.data_compra + p.num_parcelas * interval '1 month')::date + 10
        and not exists (
          select 1 from transacoes_bancarias o
          where o.user_id = u and o.vinculo_tipo = 'parcelamento' and o.vinculo_id = p.id
            and o.id <> t.id and abs(o.data - t.data) < 20)
        and (select count(*) from transacoes_bancarias o
             where o.user_id = u and o.vinculo_tipo = 'parcelamento' and o.vinculo_id = p.id
               and o.id <> t.id) < p.num_parcelas;
      if coalesce(array_length(alvos, 1), 0) = 1 and auto_ok then
        perform _vincular(t.id, u, 'parcelamento', alvos[1], true, null);
        casadas := casadas + 1;
        continue;
      end if;
      cand := cand || (
        select coalesce(jsonb_agg(jsonb_build_object('tipo', 'parcelamento', 'id', p.id,
                 'descricao', p.descricao, 'valor', p.valor_parcela)), '[]'::jsonb)
        from parcelamentos p where p.id = any(coalesce(alvos, '{}')));
    end if;

    -- 2b. Salario de folha (14.23): o banco traz o LIQUIDO. Casa com o
    -- recorrente de salario pelo liquido esperado (ate 10%) ou pelo nome no
    -- banco ja aprendido; o ciclo e o de data + 5 dias (o salario cai alguns
    -- dias antes do dia de recebimento do app). O bruto do mes e recalculado
    -- em _pagar_execucao.
    if t.tipo_conta = 'BANK' and t.sentido = 'receita' and t.transferencia_propria is not true then
      ciclo_sal := ciclo((t.data + 5)::date);
      select count(*) into n
      from recorrentes r
      left join execucoes e on e.user_id = u and e.recorrente_id = r.id and e.ciclo = ciclo_sal
      where r.user_id = u and r.ativo and not r.estimado and r.tipo = 'receita' and r.meio_pagamento = 'folha'
        and ciclo_caixa(r.data_inicio, r.meio_pagamento, u) <= ciclo_sal
        and (r.data_fim is null or ciclo_sal <= ciclo_caixa(r.data_fim, r.meio_pagamento, u))
        and (abs(t.valor - liquido_esperado(u, coalesce(e.valor_realizado, r.valor_previsto), ciclo_sal))
               <= liquido_esperado(u, coalesce(e.valor_realizado, r.valor_previsto), ciclo_sal) * 0.10
             or r.nome_banco = desc_t)
        and not exists (select 1 from transacoes_bancarias o
                        where o.user_id = u and o.vinculo_tipo = 'execucao' and o.vinculo_id = e.id);
      if n = 1 and auto_ok and (t.tipo_operacao = 'FOLHA_PAGAMENTO' or exists (
            select 1 from recorrentes r where r.user_id = u and r.meio_pagamento = 'folha'
              and r.tipo = 'receita' and r.nome_banco = desc_t)) then
        select r.* into r_alvo
        from recorrentes r
        left join execucoes e on e.user_id = u and e.recorrente_id = r.id and e.ciclo = ciclo_sal
        where r.user_id = u and r.ativo and not r.estimado and r.tipo = 'receita' and r.meio_pagamento = 'folha'
          and ciclo_caixa(r.data_inicio, r.meio_pagamento, u) <= ciclo_sal
          and (r.data_fim is null or ciclo_sal <= ciclo_caixa(r.data_fim, r.meio_pagamento, u))
          and (abs(t.valor - liquido_esperado(u, coalesce(e.valor_realizado, r.valor_previsto), ciclo_sal))
                 <= liquido_esperado(u, coalesce(e.valor_realizado, r.valor_previsto), ciclo_sal) * 0.10
               or r.nome_banco = desc_t)
          and not exists (select 1 from transacoes_bancarias o
                          where o.user_id = u and o.vinculo_tipo = 'execucao' and o.vinculo_id = e.id);
        perform _pagar_execucao(t.id, u, r_alvo.id, ciclo_sal, t.valor, t.data, true);
        casadas := casadas + 1;
        continue;
      end if;
      -- Hora extra grande, 13o etc.: vira sugestao (ate 40% de diferenca).
      cand := cand || (
        select coalesce(jsonb_agg(jsonb_build_object('tipo', 'recorrente', 'id', r.id, 'ciclo', ciclo_sal,
                 'descricao', r.descricao || ' (liquido esperado ' ||
                   to_char(liquido_esperado(u, coalesce(e.valor_realizado, r.valor_previsto), ciclo_sal), 'FM999G990D00') || ')',
                 'valor', coalesce(e.valor_realizado, r.valor_previsto))), '[]'::jsonb)
        from recorrentes r
        left join execucoes e on e.user_id = u and e.recorrente_id = r.id and e.ciclo = ciclo_sal
        where r.user_id = u and r.ativo and not r.estimado and r.tipo = 'receita' and r.meio_pagamento = 'folha'
          and ciclo_caixa(r.data_inicio, r.meio_pagamento, u) <= ciclo_sal
          and (r.data_fim is null or ciclo_sal <= ciclo_caixa(r.data_fim, r.meio_pagamento, u))
          and abs(t.valor - liquido_esperado(u, coalesce(e.valor_realizado, r.valor_previsto), ciclo_sal))
                <= liquido_esperado(u, coalesce(e.valor_realizado, r.valor_previsto), ciclo_sal) * 0.40
          and not exists (select 1 from transacoes_bancarias o
                          where o.user_id = u and o.vinculo_tipo = 'execucao' and o.vinculo_id = e.id));
    end if;

    -- 2d. Parcelamento pago pela conta (financiamento, emprestimo, carne).
    if t.tipo_conta = 'BANK' and t.sentido = 'despesa' and t.transferencia_propria is not true then
      select array_agg(p.id) into alvos
      from parcelamentos p
      where p.user_id = u and p.meio_pagamento <> 'credito'
        and abs(p.valor_parcela - t.valor) <= 0.05
        and t.data between p.data_compra - 10
                       and (p.data_compra + p.num_parcelas * interval '1 month')::date + 15
        and not exists (
          select 1 from transacoes_bancarias o
          where o.user_id = u and o.vinculo_tipo = 'parcelamento' and o.vinculo_id = p.id
            and o.id <> t.id and abs(o.data - t.data) < 20)
        and (select count(*) from transacoes_bancarias o
             where o.user_id = u and o.vinculo_tipo = 'parcelamento' and o.vinculo_id = p.id
               and o.id <> t.id) < p.num_parcelas;
      if coalesce(array_length(alvos, 1), 0) = 1 and auto_ok and (
           not eh_transferencia(t)
           or exists (select 1 from transacoes_bancarias o
                      where o.user_id = u and o.vinculo_tipo = 'parcelamento' and o.vinculo_id = alvos[1]
                        and normalizar_descricao(o.descricao) = desc_t)) then
        perform _vincular(t.id, u, 'parcelamento', alvos[1], true, null);
        casadas := casadas + 1;
        continue;
      end if;
      cand := cand || (
        select coalesce(jsonb_agg(jsonb_build_object('tipo', 'parcelamento', 'id', p.id,
                 'descricao', p.descricao, 'valor', p.valor_parcela)), '[]'::jsonb)
        from parcelamentos p where p.id = any(coalesce(alvos, '{}')));
    end if;

    -- 3. Recorrente nao estimado: valor exato, ou nome no banco com valor ate 20%.
    --    O ciclo e escolhido POR RECORRENTE (ciclo_do_recorrente, 15.1): o da
    --    data do banco ou um vizinho cuja data prevista esteja a ate 5 dias,
    --    com execucao livre. Cobre conta que vence perto da virada do ciclo
    --    (dia 4) paga um ou dois dias antes ou depois.
    select count(*) into n
    from recorrentes r
    cross join lateral (select ciclo_do_recorrente(u, r, t, ciclo_t, desc_t) as c) x
    where r.user_id = u and r.ativo and not r.estimado and r.tipo = t.sentido
      and (r.meio_pagamento = 'credito') = (t.tipo_conta = 'CREDIT')
      and x.c is not null;
    if n > 0 then
      select r.*, x.c as ciclo_r, similarity(normalizar_descricao(r.descricao), desc_t) as sim,
             (r.nome_banco = desc_t) as pelo_nome
        into r_alvo
      from recorrentes r
      cross join lateral (select ciclo_do_recorrente(u, r, t, ciclo_t, desc_t) as c) x
      where r.user_id = u and r.ativo and not r.estimado and r.tipo = t.sentido
        and (r.meio_pagamento = 'credito') = (t.tipo_conta = 'CREDIT')
        and x.c is not null
      order by (r.nome_banco = desc_t) desc nulls last, sim desc
      limit 1;
      if n = 1 and auto_ok and (
           coalesce(r_alvo.pelo_nome, false)
           or r_alvo.sim >= 0.2
           or (t.tipo_conta = 'BANK' and abs(t.data - dia_no_ciclo(r_alvo.ciclo_r, r_alvo.dia_referencia)) <= 3)
         ) then
        perform _pagar_execucao(t.id, u, r_alvo.id, r_alvo.ciclo_r, t.valor, t.data, true);
        casadas := casadas + 1;
        continue;
      end if;
      cand := cand || (
        select coalesce(jsonb_agg(jsonb_build_object('tipo', 'recorrente', 'id', r.id, 'ciclo', x.c,
                 'descricao', r.descricao, 'valor', coalesce(e.valor_realizado, r.valor_previsto))), '[]'::jsonb)
        from recorrentes r
        cross join lateral (select ciclo_do_recorrente(u, r, t, ciclo_t, desc_t) as c) x
        left join execucoes e on e.user_id = u and e.recorrente_id = r.id and e.ciclo = x.c
        where r.user_id = u and r.ativo and not r.estimado and r.tipo = t.sentido
          and (r.meio_pagamento = 'credito') = (t.tipo_conta = 'CREDIT')
          and x.c is not null);
    end if;

    -- 4. Lancamento manual existente.
    select count(*) into n
    from avulsos a
    where a.user_id = u and a.transacao_banco_id is null and a.tipo = t.sentido
      and (a.meio_pagamento = 'credito') = (t.tipo_conta = 'CREDIT')
      and a.valor = t.valor and abs(a.data - ref_compra) <= 2;
    if n = 1 and auto_ok then
      select a.* into a_alvo
      from avulsos a
      where a.user_id = u and a.transacao_banco_id is null and a.tipo = t.sentido
        and (a.meio_pagamento = 'credito') = (t.tipo_conta = 'CREDIT')
        and a.valor = t.valor and abs(a.data - ref_compra) <= 2;
      perform _vincular(t.id, u, 'avulso', a_alvo.id, true, null);
      casadas := casadas + 1;
      continue;
    end if;
    cand := cand || (
      select coalesce(jsonb_agg(jsonb_build_object('tipo', 'avulso', 'id', a.id,
               'descricao', a.descricao, 'valor', a.valor, 'data', a.data)), '[]'::jsonb)
      from avulsos a
      where a.user_id = u and a.transacao_banco_id is null and a.tipo = t.sentido
        and (a.meio_pagamento = 'credito') = (t.tipo_conta = 'CREDIT')
        and abs(a.valor - t.valor) <= t.valor * 0.10 and abs(a.data - ref_compra) <= 3);

    -- 4b. Encargo evidente sem outro candidato: confirma como despesa em
    -- "Juros e tarifas" (vinculo_automatico; Desfazer apaga o avulso).
    if cand = '[]'::jsonb and auto_ok and eh_juros_tarifa(t) then
      cat_enc := _categoria_juros_tarifas(u);
      insert into avulsos (user_id, data, descricao, tipo, categoria_id, meio_pagamento, valor, transacao_banco_id)
      values (u, coalesce(t.data_compra_original, t.data), t.descricao, 'despesa', cat_enc, meio_t, t.valor, t.id)
      returning id into par;
      update transacoes_bancarias
         set estado = 'confirmada', vinculo_tipo = 'avulso', vinculo_id = par,
             vinculo_automatico = true, candidatos = '[]'::jsonb, atualizada_em = now()
       where id = t.id and user_id = u;
      casadas := casadas + 1;
      continue;
    end if;

    -- 4c. Deposito em dinheiro sem lancamento que case: receita (14.36).
    if cand = '[]'::jsonb and auto_ok and eh_deposito_dinheiro(t) then
      cat_enc := _categoria_deposito(u);
      insert into avulsos (user_id, data, descricao, tipo, categoria_id, meio_pagamento, valor, transacao_banco_id)
      values (u, t.data, t.descricao, 'receita', cat_enc, meio_t, t.valor, t.id)
      returning id into par;
      update transacoes_bancarias
         set estado = 'confirmada', vinculo_tipo = 'avulso', vinculo_id = par,
             vinculo_automatico = true, candidatos = '[]'::jsonb, atualizada_em = now()
       where id = t.id and user_id = u;
      casadas := casadas + 1;
      continue;
    end if;

    -- 4d. Aplicacao/resgate de investimento DENTRO da conta corrente (CDB
    -- "Porquinho" do Inter, RDB do Nubank; 15.2): Guardar (saida) ou Resgate
    -- (entrada) da poupanca, confirmado sozinho como os encargos (4b).
    if cand = '[]'::jsonb and auto_ok and eh_movimento_investimento(t) then
      cat_enc := _categoria_poupanca(u, t.sentido);
      insert into avulsos (user_id, data, descricao, tipo, categoria_id, meio_pagamento, valor, transacao_banco_id)
      values (u, t.data, t.descricao, t.sentido, cat_enc, meio_t, t.valor, t.id)
      returning id into par;
      update transacoes_bancarias
         set estado = 'confirmada', vinculo_tipo = 'avulso', vinculo_id = par,
             vinculo_automatico = true, candidatos = '[]'::jsonb, atualizada_em = now()
       where id = t.id and user_id = u;
      casadas := casadas + 1;
      continue;
    end if;

    -- 5. Sem casamento: sugestao de categoria pelas regras aprendidas.
    update transacoes_bancarias
       set candidatos = cand,
           categoria_sugerida_id = (
             select rc.categoria_id from regras_categoria rc
             where rc.user_id = u and rc.ativa and rc.confirmacoes >= 2
               and desc_t like rc.padrao || '%'
             order by length(rc.padrao) desc
             limit 1),
           atualizada_em = now()
     where id = t.id and user_id = u;
  end loop;

  return casadas;
end;
$function$;


-- opcoes_de_vinculo: recorrentes tambem dos ciclos vizinhos (data prevista a
-- ate 5 dias), cada um com o proprio ciclo.
create or replace function public.opcoes_de_vinculo(p_id uuid)
returns jsonb language plpgsql stable
set search_path = public, extensions as $$
declare
  t transacoes_bancarias;
  c date;
  r jsonb;
begin
  select * into t from transacoes_bancarias
   where id = p_id and user_id = auth.uid() and estado = 'para_revisar';
  if not found then raise exception 'transacao nao encontrada ou ja revisada'; end if;
  c := ciclo_caixa(t.data,
         coalesce(t.meio_inferido, case when t.tipo_conta = 'CREDIT' then 'credito' else 'debito' end::meio_pagamento),
         t.user_id);

  select coalesce(jsonb_agg(x.o order by abs((x.o ->> 'valor')::numeric - t.valor), x.dist), '[]'::jsonb) into r
  from (
    select jsonb_build_object('tipo', 'avulso', 'id', a.id, 'descricao', a.descricao,
                              'valor', a.valor, 'data', a.data) as o, 0 as dist
    from avulsos a
    where a.user_id = t.user_id and a.tipo = t.sentido and a.transacao_banco_id is null
      and ciclo_caixa(a.data, a.meio_pagamento, a.user_id) = c
    union all
    select jsonb_build_object('tipo', 'recorrente', 'id', f.origem_id, 'ciclo', f.ciclo,
                              'descricao', f.descricao, 'valor', f.valor),
           abs(t.data - dia_no_ciclo(f.ciclo, f.dia_referencia::int))
    from v_fluxo f
    where f.user_id = t.user_id and f.origem = 'recorrente' and f.tipo = t.sentido
      and (f.ciclo = c
           or (f.ciclo in ((c - interval '1 month')::date, (c + interval '1 month')::date)
               and f.meio_pagamento <> 'credito'
               and abs(t.data - dia_no_ciclo(f.ciclo, f.dia_referencia::int)) <= 5))
      and not exists (
        select 1 from execucoes e
        join transacoes_bancarias o on o.vinculo_tipo = 'execucao' and o.vinculo_id = e.id
        where e.user_id = t.user_id and e.recorrente_id = f.origem_id::uuid and e.ciclo = f.ciclo)
    union all
    select jsonb_build_object('tipo', 'parcelamento', 'id', f.origem_id,
                              'descricao', f.descricao, 'valor', f.valor), 0
    from v_fluxo f
    where f.user_id = t.user_id and f.ciclo = c and f.origem = 'parcelamento' and t.sentido = 'despesa'
  ) x;
  return r;
end;
$$;

-- 4. Config da usuaria: sem a linha, fatura_vence devolve nulo e o credito
-- fica sem ciclo. Cria para quem ja existe; num projeto novo, rodar de novo
-- depois de criar a usuaria (passo de instalacao, ESPECIFICACAO.md 15.4).
-- Sem gatilho no auth.users: app de uma usuaria, cadastro desligado.
insert into config (user_id) select id from auth.users on conflict (user_id) do nothing;
