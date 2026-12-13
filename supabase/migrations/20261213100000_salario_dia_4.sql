-- Regra do salario deste app (ESPECIFICACAO.md 0.5 e 15.1): salario no DIA 4
-- de cada mes, financiando o PROPRIO mes.
--
-- O motor herdado supunha salario no penultimo dia do mes financiando o mes
-- seguinte. Tudo no motor (fatura_vencimento_no_ciclo, dia_no_ciclo,
-- ciclo_caixa, views, casamento do salario) deriva destas quatro funcoes, entao
-- trocar a regra e trocar so elas -- com as mesmas assinaturas e a mesma
-- volatilidade (immutable), para nenhuma view precisar ser recriada.
--
-- Regra:
--   - data_recebimento(mes) = dia 4 do mes; sabado -> sexta (dia 3);
--     domingo -> sexta (dia 2). Feriados nao sao considerados.
--   - o ciclo rotulado M comeca no salario de M e termina na vespera do
--     salario de M+1. Ex.: ciclo de outubro/2026 = 02/10/2026 (dia 4 e
--     domingo) a 03/11/2026.
--
-- Para mudar o dia depois: so a constante de dia_salario() (e conferir que o
-- rotulo continua sendo o proprio mes: vale para salario na primeira metade do
-- mes; salario no fim do mes volta para a regra antiga, rotulo = mes seguinte).

create or replace function dia_salario()
returns int language sql immutable as $$
  select 4;
$$;

create or replace function data_recebimento(mes date)
returns date language sql immutable as $$
  select case extract(isodow from d)
           when 6 then d - 1   -- sabado  -> sexta anterior
           when 7 then d - 2   -- domingo -> sexta anterior
           else d
         end
  from (select (date_trunc('month', mes)::date + (dia_salario() - 1)) as d) t;
$$;

-- Ciclo ao qual uma data de caixa pertence (primeiro dia do mes-rotulo).
-- Antes do salario do mes, a data ainda e do ciclo do mes anterior.
create or replace function ciclo(d date)
returns date language sql immutable as $$
  select case when d >= data_recebimento(d)
              then  date_trunc('month', d)::date
              else (date_trunc('month', d) - interval '1 month')::date
         end;
$$;

-- O ciclo rotulado C vai do salario de C ate a vespera do salario de C+1.
create or replace function ciclo_inicio(c date)
returns date language sql immutable as $$
  select data_recebimento(date_trunc('month', c)::date);
$$;

create or replace function ciclo_fim(c date)
returns date language sql immutable as $$
  select data_recebimento((date_trunc('month', c) + interval '1 month')::date) - 1;
$$;

-- Funcao auxiliar nova: mesmos privilegios das demais de calendario (chamada
-- de dentro de views security_invoker, entao authenticated precisa de EXECUTE).
revoke all on function dia_salario() from public, anon;
grant execute on function dia_salario() to authenticated;

-- Cartoes desta pessoa vencem no dia 4 (fechamento ~27 do mes anterior).
-- Editavel na Configuracao; aqui so o padrao de quem ainda nao salvou.
alter table config alter column dia_vencimento set default 4;

-- dia_no_ciclo supunha que o ciclo comeca no mes ANTERIOR ao rotulo (regra
-- antiga: ciclo de setembro = 28/08 a 28/09) e, quando o dia caia antes do
-- inicio, usava o mes do rotulo. Com o salario no dia 4 o ciclo comeca no
-- proprio mes do rotulo, e esse ramo devolvia uma data FORA do ciclo (ciclo de
-- setembro/2026 = 04/09 a 01/10; dia 2 virava 02/09). Versao generica: o dia no
-- mes em que o ciclo comeca; se ja passou, o mesmo dia no mes seguinte,
-- limitado ao fim do mes e ao fim do ciclo. Na regra antiga da o mesmo valor.
create or replace function dia_no_ciclo(c date, dia int)
returns date language sql immutable as $$
  with l as (
    select ciclo_inicio(c) as ini, ciclo_fim(c) as fim,
           date_trunc('month', ciclo_inicio(c))::date as m1
  ),
  candidatos as (
    select l.ini, l.fim,
           l.m1 + (least(dia, extract(day from (l.m1 + interval '1 month - 1 day'))::int) - 1) as no_mes_inicio,
           (l.m1 + interval '1 month')::date
             + (least(dia, extract(day from (l.m1 + interval '2 months - 1 day'))::int) - 1) as no_mes_seguinte
    from l
  )
  select case when no_mes_inicio >= ini then no_mes_inicio
              else least(no_mes_seguinte, fim) end
  from candidatos;
$$;
